package com.example.guardme

import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

/** No Flutter, file, network or emergency dependencies. The submitter owns reference clips
 * and must leave them intact until the session is idle. Results contain no audio. */
internal class AudioSession(
    private val source: () -> Input,
    private val permitted: () -> Boolean,
    private val recognize: (ByteArray, () -> Boolean) -> AcousticKeyword.Verdict
) {
    interface Input : AutoCloseable {
        fun open()
        /** Nonblocking. Zero means wait, LOST requests one fresh recorder. */
        fun read(dst: ShortArray): Int
    }
    companion object {
        const val LOST = -1
        const val SILENCED = -2
        private val owner = AtomicBoolean()
    }
    enum class State { IDLE, OPENING, CAPTURING, RECOVERING, STOPPING, STOPPED,
        DENIED, UNAVAILABLE, SILENCED, INTERRUPTED, TIMEOUT, ERROR }
    data class Result(val start: Long, val end: Long, val clipped: Int, val limited: Boolean,
                      val verdict: AcousticKeyword.Verdict, val processingNs: Long,
                      val emittedNs: Long, val readySample: Long)
    @Volatile var state = State.IDLE
        private set
    @Volatile var droppedSegments = 0
        private set
    @Volatile var consumed = 0L
        private set
    @Volatile var initializationNs = 0L
        private set
    @Volatile private var running = false
    @Volatile private var cancelled = false
    private var last: Result? = null
    var singleTake = false
    // Monitor callbacks only schedule a main-thread drain. No audio leaves this worker.
    var monitorSignal: (() -> Unit)? = null
    @Volatile var processing = false
        private set
    val busy get() = running

    @Synchronized fun poll(): Result? = last.also { last = null }

    @Synchronized fun start(): Boolean {
        if (running) return false
        if (!permitted()) {
            state = State.DENIED
            return false
        }
        if (!owner.compareAndSet(false, true)) return false
        state = State.OPENING
        cancelled = false
        last = null
        droppedSegments = 0
        consumed = 0
        initializationNs = 0
        processing = false
        running = true
        Thread({ capture() }, "GuardME foreground PCM").start()
        return true
    }

    @Synchronized fun stop(reason: State = State.STOPPED) {
        if (!running || cancelled) return
        cancelled = true
        last = null
        state = if (reason == State.STOPPED) State.STOPPING else reason
    }

    @Synchronized private fun transition(next: State) {
        if (!cancelled) {
            state = next
            monitorSignal?.invoke()
        }
    }

    private fun capture() {
        val worker = Executors.newSingleThreadExecutor { Thread(it, "GuardME offline DTW") }
        val occupied = AtomicBoolean()
        val input = ShortArray(SpeechStream.FRAME)
        val stream = SpeechStream(enrollment = singleTake || monitorSignal != null,
            monitoring = monitorSignal != null) { segment ->
            if (cancelled || !occupied.compareAndSet(false, true)) {
                segment.pcm.fill(0)
                droppedSegments++
            } else {
                if (singleTake) processing = true
                val emitted = System.nanoTime()
                worker.execute {
                    try {
                        if (!cancelled) {
                            val begin = System.nanoTime()
                            val verdict = try {
                                recognize(segment.pcm) { cancelled }
                            } catch (e: AcousticKeyword.Invalid) {
                                AcousticKeyword.Verdict(null, null, null, "Rejected", e.reason)
                            }
                            synchronized(this) {
                                if (!permitted()) stop(State.DENIED)
                                if (!cancelled) last = Result(segment.start, segment.end, segment.clipped,
                                    segment.limited, verdict, System.nanoTime() - begin, emitted, segment.ready)
                                if (!cancelled) monitorSignal?.invoke()
                            }
                        }
                    } catch (_: Exception) {
                        stop(State.ERROR)
                    } finally {
                        segment.pcm.fill(0)
                        occupied.set(false)
                    }
                }
            }
        }
        val start = System.nanoTime()
        try {
            var retries = 0
            while (!cancelled && !processing) {
                if (!permitted()) { stop(State.DENIED); break }
                source().use { recorder ->
                    recorder.open()
                    if (initializationNs == 0L) initializationNs = System.nanoTime() - start
                    if (stream.ready) transition(State.CAPTURING)
                    val epoch = System.nanoTime()
                    val base = consumed
                    while (!cancelled && !processing) {
                        if (!permitted()) { stop(State.DENIED); break }
                        val now = System.nanoTime()
                        if (monitorSignal == null && now - start >= (if (singleTake) 12L else 60L) * 1_000_000_000L) { stop(State.TIMEOUT); break }
                        if (now - epoch > (consumed - base) * 62500L + 1_500_000_000L) {
                            stop(State.INTERRUPTED)
                            break
                        }
                        when (val n = recorder.read(input)) {
                            LOST -> {
                                if (monitorSignal != null || retries++ != 0) stop(State.INTERRUPTED)
                                else transition(State.RECOVERING)
                                break
                            }
                            SILENCED -> { stop(State.SILENCED); break }
                            0 -> Thread.sleep(10)
                            in 1..input.size -> {
                                if (cancelled) break
                                val starting = !stream.ready
                                stream.feed(input, n)
                                if (starting && stream.ready) transition(State.CAPTURING)
                                consumed += n
                            }
                            else -> { stop(State.ERROR); break }
                        }
                    }
                }
                if (!cancelled && !processing) {
                    stream.clear()
                    input.fill(0)
                    Thread.sleep(100)
                }
            }
        } catch (_: SecurityException) {
            stop(State.DENIED)
        } catch (_: Exception) {
            stop(if (initializationNs == 0L) State.UNAVAILABLE else State.ERROR)
        } finally {
            input.fill(0)
            stream.clear()
            worker.shutdown()
            // No restart until cancellation has been observed and the final PCM copy erased.
            while (!worker.awaitTermination(1, TimeUnit.SECONDS)) { /* wait off the UI thread */ }
            synchronized(this) {
                if (state == State.STOPPING) state = State.STOPPED
                running = false
                owner.set(false)
                monitorSignal?.invoke()
            }
        }
    }
}

internal fun matchSegment(pcm: ByteArray, bank: Map<String, List<AcousticKeyword.Clip>>,
                          cancelled: () -> Boolean = { false }): AcousticKeyword.Verdict {
    val clip = AcousticKeyword.extract(pcm, cancelled)
    return try { AcousticKeyword.compareBank(clip, bank, cancelled) }
    finally { clip.erase() }
}

internal fun matchSegment(pcm: ByteArray, bank: TemplateLibrary, cancelled: () -> Boolean = { false }) =
    bank.recognize(pcm, cancelled = cancelled).asVerdict()
