package com.example.guardme

import kotlin.math.sqrt

internal enum class Stream { ACCEL, GYRO }

// One foreground owner on a serialized callback thread. unregister removes only
// this subscription, including after a partially successful registration.
internal interface SensorPort {
    fun maximumRange(stream: Stream): Float?
    fun register(session: SensorSession, stream: Stream, periodUs: Int, latencyUs: Int): Boolean
    fun unregister(session: SensorSession)
}

internal class Qualification(private val port: SensorPort) {
    private var current: SensorSession? = null

    fun start(nowNs: Long, sensitivity: String = "Medium"): Boolean {
        if (current != null) return true
        val ranges = FloatArray(2)
        for (stream in Stream.entries) {
            val limit = port.maximumRange(stream) ?: return false
            if (!limit.isFinite() || limit <= 0) return false
            ranges[stream.ordinal] = limit
        }
        val session = SensorSession(nowNs, ranges, FallEpisode(sensitivity))
        try {
            for (stream in Stream.entries) {
                if (!port.register(session, stream, 20_000, 0)) return false
            }
            current = session
            session.active = true
            return true
        } catch (_: RuntimeException) {
            return false
        } finally {
            if (current !== session) port.unregister(session)
        }
    }

    // Also used on loss of visibility, lock or sensor loss. Restart explicitly.
    fun stop() {
        val session = current ?: return
        current = null
        session.active = false
        port.unregister(session)
    }
}

private const val MS = 1_000_000L
private const val GAP = 120 * MS
private const val AGE = 200 * MS
private const val G = 9.80665
private const val CAPACITY = 8

// SensorEvent.values belongs to Android. Copy only xyz into preallocated slots.
private class Queue {
    private val times = LongArray(CAPACITY)
    private val vectors = Array(CAPACITY) { FloatArray(3) }
    private var head = 0
    var size = 0
    var last = -1L
    val time get() = times[head]
    val axes get() = vectors[head]

    fun add(t: Long, v: FloatArray) {
        val slot = (head + size) % CAPACITY
        times[slot] = t
        v.copyInto(vectors[slot], endIndex = 3)
        size++
        last = t
    }

    fun pop() {
        head = (head + 1) % CAPACITY
        size--
    }
}

internal class SensorSession(private var floor: Long, private val ranges: FloatArray,
                             private val episode: FallInput = FallEpisode()) {
    private val accel = Queue()
    private val gyro = Queue()
    private var rotationTime = -1L
    private var receipt = floor
    internal var active = false
        set(value) {
            field = value
            if (!value) clear(receipt)
        }

    var pairs = 0L
        private set
    var candidates = 0L
        private set
    var breaks = 0L
        private set
    var lastG = 0.0
        private set
    var spin = 0.0
        private set

    private fun clear(boundary: Long) {
        floor = maxOf(floor, boundary)
        accel.size = 0
        gyro.size = 0
        accel.last = -1
        gyro.last = -1
        rotationTime = -1
        lastG = 0.0
        spin = 0.0
        episode.reset()
    }

    private fun interrupt() {
        breaks++
        clear(receipt)
    }

    fun accept(stream: Stream, t: Long, now: Long, xyz: FloatArray) {
        if (!active || t < floor || now < receipt) return
        receipt = now
        val q = if (stream == Stream.ACCEL) accel else gyro
        if (t <= q.last) return
        if (now - t !in 0L..AGE || xyz.size < 3 || (0..2).any { !xyz[it].isFinite() || kotlin.math.abs(xyz[it]) > ranges[stream.ordinal] } ||
            q.size == CAPACITY || (q.last >= 0 && (t - q.last > GAP || t / MS == q.last / MS))) {
            return interrupt()
        }
        if (stream == Stream.ACCEL) episode.observeMotion(t, now, xyz)
        q.add(t, xyz)
        // Only consume up to the slower stream's latest timestamp. Gyro wins
        // ties so no acceleration ever sees rotation from its future.
        val through = minOf(accel.last, gyro.last)
        while (true) {
            val g = gyro.size > 0 && gyro.time <= through
            val a = accel.size > 0 && accel.time <= through
            if (!g && !a) return
            val next = if (g && (!a || gyro.time <= accel.time)) gyro else accel
            if (now - next.time > AGE) return interrupt()
            val v = next.axes
            val norm = sqrt(v.sumOf { it.toDouble() * it })
            if (next === gyro) {
                rotationTime = next.time
                spin = norm
                episode.gyro(rotationTime / MS, v)
            } else if (rotationTime >= 0) {
                if (next.time - rotationTime > GAP || now - rotationTime > AGE) return interrupt()
                lastG = norm / G
                pairs++
                if (episode.sample(next.time / MS, lastG)) candidates++
            }
            next.pop()
        }
    }
}
