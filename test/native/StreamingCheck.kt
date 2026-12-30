package com.example.guardme

import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.math.*
import kotlin.random.Random

private fun silence(n: Int) = ShortArray(n * SpeechStream.FRAME)
private fun tone(n: Int = 25, amp: Int = 6000, hz: Int = 400) =
    ShortArray(n * SpeechStream.FRAME) {
        (amp * sin(it * 2 * PI * hz / 16000)).roundToInt().coerceIn(-32768, 32767).toShort()
    }
private fun noise(n: Int, amp: Int): ShortArray {
    val rng = Random(617)
    return ShortArray(n * SpeechStream.FRAME) { rng.nextInt(-amp, amp + 1).toShort() }
}
private fun segments(samples: ShortArray, chunk: Int = 320): List<SpeechStream.Segment> {
    val results = mutableListOf<SpeechStream.Segment>()
    val stream = SpeechStream { results.add(it) }
    var start = 0
    while (start < samples.size) {
        val end = min(samples.size, start + chunk)
        stream.feed(samples.copyOfRange(start, end))
        start = end
    }
    check(stream.samples == samples.size.toLong())
    stream.clear()
    return results
}

private class Fake(private val data: ShortArray = shortArrayOf(), val terminal: Int = 0,
                   val failure: Boolean = false) : AudioSession.Input {
    @Volatile var closed = false
    var i = 0
    override fun open() { check(!failure) }
    override fun read(dst: ShortArray): Int {
        if (i == data.size) return terminal
        val n = min(113, data.size - i)
        data.copyInto(dst, 0, i, i + n)
        i += n
        return n
    }
    override fun close() { closed = true }
}

private fun until(done: () -> Boolean) {
    val limit = System.nanoTime() + 3_000_000_000L
    while (!done()) {
        check(System.nanoTime() < limit) { "Timed out" }
        Thread.sleep(2)
    }
}

fun main() {
    var passed = 0
    fun test(name: String, block: () -> Unit) {
        block()
        passed++
        println("PASS $name")
    }
    val utterance = silence(25) + tone() + silence(25)
    val click = silence(20).also { it[500] = 32767 }
    fun guided(data: ShortArray): List<SpeechStream.Segment> {
        val results = mutableListOf<SpeechStream.Segment>()
        val stream = SpeechStream(enrollment = true) { results.add(it) }
        check(!stream.ready)
        stream.feed(data, 18 * 320)
        check(stream.ready)
        stream.feed(data.copyOfRange(18 * 320, data.size))
        stream.clear()
        check(!stream.ready)
        return results
    }
    test("Vivo steady floor reproduces cutoff without calibration") {
        val bed = tone(330, 160, 150)
        check(segments(bed).single().limited)
        check(guided(bed).isEmpty())
    }
    test("guided steady hum with voice, pause and louder tail") {
        val x = tone(40, 160, 150) + tone(12) + tone(15, 160, 150) +
            tone(15, 4000) + tone(260, 400, 150)
        val event = guided(x).single()
        check(!event.limited && event.start == 25L * 320 && event.end == 90L * 320)
    }
    test("post-speech room gain does not retrigger every 480 ms") {
        val bed = tone(240, 280, 150)
        val x = silence(30) + tone(25) + bed + tone(25, 1900) + bed
        val events = guided(x)
        check(events.size == 2) { "expected two independent events, got ${events.size}" }
        check(events.last().start == (30+25+240-15)*320L)
    }
    test("subsequent quiet speech has its own peak") {
        val events = guided(silence(30) + tone(20, 12000) + tone(60, 100, 150) +
            tone(25, 500) + tone(50, 100, 150))
        check(events.size == 2 && events.last().end == 143L*320)
    }
    test("guided sudden startup sound and quiet voice") {
        val x = silence(25).also { it[120] = 18000 } + tone(18, 35) + silence(30)
        check(guided(x).single().ready == 64L * 320)
    }
    test("guided continuous loud sound remains bounded") {
        check(guided(silence(30) + tone(330)).single().limited)
    }
    test("monitor silence then delayed speech") {
        val events = guided(silence(3300) + tone(25) + silence(30))
        check(events.size == 1 && !events.single().limited)
    }
    test("monitor cap then recovery") {
        val events = guided(silence(25) + tone(340) + silence(50) + tone(25) + silence(30))
        check(events.size == 2 && events.first().limited && !events.last().limited)
    }
    fun monitored(data: ShortArray): List<SpeechStream.Segment> {
        val results = mutableListOf<SpeechStream.Segment>()
        val stream = SpeechStream(enrollment = true, monitoring = true) { results.add(it) }
        stream.feed(data)
        stream.clear()
        return results
    }
    test("monitor elevated floor after cap") {
        val bed = tone(100, 650, 150)
        val events = monitored(silence(25) + tone(310, 3000) + bed + tone(25, 4000) + bed)
        check(events.first().limited && events.size == 2 && !events.last().limited)
    }
    test("monitor gain jump before delayed word") {
        val bed = tone(100, 650, 150)
        val events = monitored(silence(25) + bed + tone(25, 4000) + bed)
        check(events.size == 1 && !events.single().limited && events.single().start == 110L * 320)
    }
    test("monitor steady bed never generates a short candidate") {
        val events = monitored(silence(25) + tone(800, 650, 150))
        check(events.size == 1 && events.single().limited)
    }
    test("adaptive short speech preserves original samples") {
        val x = silence(50) + tone(25,350) + silence(35)
        val e = monitored(x).single()
        check(e.start == 35L*320 && e.end == 83L*320 && !e.limited)
        val copy = ShortArray(e.pcm.size / 2)
        ByteBuffer.wrap(e.pcm).order(ByteOrder.LITTLE_ENDIAN).asShortBuffer().get(copy)
        check(copy.contentEquals(x.copyOfRange(e.start.toInt(),e.end.toInt())))
    }
    test("adaptive fan and impulse do not fire") {
        val x = tone(300, 400, 120)
        x[18000] = 32000
        check(monitored(x).isEmpty())
    }
    test("adaptive voice after rising and falling fan") {
        val x = tone(40,500,120) + tone(100,700,120) + tone(60,100,120) +
            tone(24,500) + tone(50,100,120)
        check(monitored(x).single().start == 185L*320)
    }
    test("adaptive delayed speech after silence") {
        check(!monitored(silence(3300) + tone(20,100) + silence(40)).single().limited)
    }
    test("monitor protects capped and clipped veto") {
        check(monitored(silence(30)+tone(340,9000)).single().limited)
        check(monitored(silence(30)+tone(25,50000)+silence(40)).single().clipped > 0)
    }
    test("local interval retains onset tail and internal pause") {
        val x = silence(30) + tone(45,800,200) + tone(14,8000) + silence(10) +
            tone(15,7400,700) + silence(35)
        val e = monitored(x).single()
        check(e.start <= 75L*320 && e.start >= 55L*320 && e.end >= 114L*320)
    }
    test("dialogue after cap cannot block a new onset") {
        val ambient = ShortArray(120*320) { i ->
            val gain = if ((i/320)%4 == 0) 600 else 220
            (gain * sin(i*2*PI*250/16000)).roundToInt().toShort()
        }
        val events = monitored(silence(25) + tone(315,2500) + ambient +
            tone(25,6000) + ambient)
        check(events.first().limited && events.drop(1).any { !it.limited && it.end >= 485L*320 })
    }
    test("silence") { check(segments(silence(200)).isEmpty()) }
    test("low noise and DC") {
        check(segments(noise(120, 5)).isEmpty())
        check(segments(ShortArray(32000) { 7000 }).isEmpty())
    }
    test("isolated impulse before speech") {
        check(segments(click + silence(25)).isEmpty())
        check(segments(click + utterance).size == 1)
    }
    test("impulse within speech") {
        val x = utterance.copyOf()
        x[9200] = 32767
        check(segments(x).single().clipped == 1)
    }
    test("continuous noise bed and adaptive floor") {
        val bed = noise(75, 120)
        val x = ShortArray(bed.size) { (bed[it] + utterance[it]).toShort() }
        check(segments(x).size == 1)
        val stream = SpeechStream { error("unexpected segment") }
        stream.feed(noise(50, 120))
        check(stream.floor > 25)
        val floor = stream.floor
        stream.feed(tone(150))
        check(stream.active && stream.floor == floor)
        stream.clear()
    }
    test("periodic high crossing signals retain onset") {
        for (frequency in listOf(3400, 4100, 5100)) {
            val x = silence(20) + tone(14, 110, frequency) + silence(22)
            check(segments(x).single().ready == 55L * 320)
        }
    }
    test("trailing broadband noise cannot indefinitely hold a segment") {
        val x = silence(5) + tone(12) + noise(100, 250)
        check(segments(x).single().ready == 38L * 320)
    }
    test("low amplitude") { check(segments(tone(15, 32) + silence(25)).size == 1) }
    test("loud") { check(segments(tone(25, 31000) + silence(25)).single().clipped == 0) }
    test("clipping flag") { check(segments(tone(25, 50000) + silence(25)).single().clipped > 0) }
    test("rolling pre-roll wraps") { check(segments(utterance).single().start == 3200L) }
    test("tail and endpoint timing") {
        val s = segments(utterance).single()
        check(s.end == 58L * 320 && s.ready == 71L * 320)
    }
    test("internal pause") {
        check(segments(tone() + silence(20) + tone() + silence(25)).single().end == 78L * 320)
    }
    test("two distinct utterances without overlapping frames") {
        val pair = segments(tone(9) + silence(21) + tone(9) + silence(25))
        check(pair.size == 2 && pair[0].end <= pair[1].start)
    }
    test("long natural duration") { check(!segments(tone(220) + silence(22)).single().limited) }
    test("stream interruption discards partial state") {
        val stream = SpeechStream { error("stale") }
        stream.feed(tone())
        stream.feed(shortArrayOf(1))
        stream.clear()
        stream.feed(silence(30))
        check(!stream.active)
    }
    test("partial reads preserve sample order") {
        for (size in listOf(1, 113, 319, 641)) {
            val s = segments(utterance, size).single()
            val view = ByteBuffer.wrap(s.pcm).order(ByteOrder.LITTLE_ENDIAN).asShortBuffer()
            for (i in 0 until view.limit()) check(view[i] == utterance[s.start.toInt()+i])
        }
    }
    test("bounded segment and rearm") {
        val items = segments(tone(800) + silence(25) + utterance)
        check(items.size == 2 && items.first().limited && items.first().pcm.size == 192000)
    }
    test("invalid input") {
        val stream = SpeechStream {}
        check(runCatching { stream.feed(shortArrayOf()) }.isFailure)
        check(runCatching { stream.feed(tone(), -1) }.isFailure)
        check(runCatching { stream.feed(shortArrayOf(1), 2) }.isFailure)
    }

    val reference = AcousticKeyword.extract(segments(tone(26) + silence(25)).single().pcm)
    val bank = mapOf("Help" to listOf(reference))
    fun session(input: () -> Fake, allowed: () -> Boolean = { true }) =
        AudioSession(input, allowed) { bytes, stop -> matchSegment(bytes, bank, stop) }
    test("multiple start requests and global ownership") {
        val a = session({ Fake() })
        val b = session({ Fake() })
        check(a.start() && !a.start() && !b.start())
        a.stop()
        until { !a.busy }
    }
    test("repeated stop releases recorder") {
        val f = Fake()
        val s = session({ f })
        check(s.start())
        until { s.state == AudioSession.State.CAPTURING }
        s.stop()
        s.stop()
        until { !s.busy }
        check(f.closed && s.state == AudioSession.State.STOPPED)
    }
    test("recognition cancellation, zero backlog and erasure") {
        val gate = CountDownLatch(1)
        var owned: ByteArray? = null
        val s = AudioSession({ Fake(utterance + utterance) }, { true }) { bytes, stop ->
            owned = bytes
            gate.countDown()
            until { stop() }
            matchSegment(bytes, bank, stop)
        }
        check(s.start())
        try {
            check(gate.await(2, TimeUnit.SECONDS))
            until { s.droppedSegments == 1 }
        } finally { s.stop() }
        until { !s.busy }
        check(owned!!.all { it.toInt() == 0 } && s.poll() == null)
    }
    test("initialization failure") {
        val f = Fake(failure = true)
        val s = session({ f })
        check(s.start())
        until { !s.busy }
        check(f.closed && s.state == AudioSession.State.UNAVAILABLE)
    }
    test("permission denied and revoked") {
        val allowed = java.util.concurrent.atomic.AtomicBoolean(false)
        val s = session({ Fake() }, allowed::get)
        check(!s.start() && s.state == AudioSession.State.DENIED)
        allowed.set(true)
        check(s.start())
        until { s.state == AudioSession.State.CAPTURING }
        allowed.set(false)
        until { !s.busy }
        check(s.state == AudioSession.State.DENIED)
    }
    test("foreground interruption") {
        val s = session({ Fake(tone()) })
        check(s.start())
        until { s.consumed > 0 }
        s.stop(AudioSession.State.INTERRUPTED)
        until { !s.busy }
        check(s.state == AudioSession.State.INTERRUPTED && s.poll() == null)
    }
    test("restart with independent recorder") {
        val s = session({ Fake(utterance) })
        repeat(2) {
            check(s.start())
            until { s.poll() != null }
            s.stop()
            until { !s.busy }
        }
    }
    test("single delivery through MFCC and DTW") {
        val s = session({ Fake(utterance) })
        check(s.start())
        var result: AudioSession.Result? = null
        until { result = s.poll(); result != null }
        check(result!!.verdict.status == "Acoustic candidate")
        check(s.poll() == null && s.consumed == utterance.size.toLong())
        s.stop()
        until { !s.busy }
    }
    test("dead recorder retry bounded") {
        var opens = 0
        val s = session({ opens++; Fake(tone(10), AudioSession.LOST) })
        check(s.start())
        until { !s.busy }
        check(opens == 2 && s.state == AudioSession.State.INTERRUPTED && s.poll() == null)
    }
    test("Android silenced simulation") {
        val s = session({ Fake(terminal = AudioSession.SILENCED) })
        check(s.start())
        until { !s.busy }
        check(s.state == AudioSession.State.SILENCED)
    }
    reference.erase()
    println("Streaming suite passed: $passed")
}
