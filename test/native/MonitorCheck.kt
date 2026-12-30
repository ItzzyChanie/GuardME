package com.example.guardme

import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.file.Files
import java.util.UUID
import java.util.concurrent.LinkedBlockingQueue
import javax.crypto.KeyGenerator
import kotlin.math.PI
import kotlin.math.sin

private fun signal(hz: Int) = ShortArray(24000) {
    val i = it - 6400
    val f = if (i < 4800) hz else hz + 275
    if (i in 0..9599) (9000 * sin(2 * PI * f * i / 16000)).toInt().toShort() else 0
}

fun main() {
    fun test(name: String, ok: Boolean) {
        check(ok) { name }
        println("PASS monitor $name")
    }
    fun waitFor(condition: () -> Boolean) {
        val until = System.nanoTime() + 4000000000L
        while (!condition()) { check(System.nanoTime() < until); Thread.sleep(4) }
    }
    val gate = MonitorGate()
    test("no configured mode", gate.begin(false, true, false) == null)
    test("no background", gate.begin(true, false, false) == null)
    test("no enrollment overlap", gate.begin(true, true, true) == null)
    val token = gate.begin(true, true, false)!!
    test("single start", gate.begin(true, true, false) == null)
    val key = KeyGenerator.getInstance("AES").generateKey()
    val dir = Files.createTempDirectory("test-monitor").toFile()
    val file = File(dir, "profile")
    val vault = VoiceVault(file, { key }, { a, b -> check(a.renameTo(b)) }, {})
    try {
        test("missing", vault.personalBank() == null)
        val refs = listOf(398, 399, 402).map { hz ->
            val pcm = ByteBuffer.allocate(48000).order(ByteOrder.LITTLE_ENDIAN)
            pcm.asShortBuffer().put(signal(hz))
            Template.extract("t$hz", Phrase.TULONG, Category.PERSONAL, "r$hz",
                "fixture", Provenance.PERSONAL_CONSENT, pcm.array())
        }
        VoiceProfile(UUID.randomUUID().toString(), Phrase.TULONG, 1, refs,
            EnrollmentMode.GUIDED).use { vault.save(it, null) }
        val sealed = file.readBytes()
        vault.personalBank()!!.use { bank ->
            test("experimental filter cannot process enrollment",
                runCatching { bank.syntheticFilterTrial(ByteArray(3200)) }.isFailure)
            test("three restored", bank.availability(Phrase.TULONG).personal == 3)
            val queue = LinkedBlockingQueue<ShortArray>()
            var opened = 0
            var closed = 0
            var allowed = true
            fun session() = AudioSession({ object : AudioSession.Input {
                override fun open() { opened++ }
                override fun close() { closed++ }
                override fun read(dst: ShortArray): Int {
                    val frame = queue.poll() ?: return 0
                    frame.copyInto(dst)
                    return frame.size
                }
            } }, { allowed }) { bytes, stop -> matchSegment(bytes, bank, stop) }
            val s = session()
            val notifications = java.util.concurrent.atomic.AtomicInteger()
            s.monitorSignal = { notifications.incrementAndGet() }
            fun speak(hz: Int): AudioSession.Result {
                val x = signal(hz)
                for (i in x.indices step 320) queue.add(x.copyOfRange(i, i+320))
                var result: AudioSession.Result? = null
                waitFor { result = s.poll(); result != null }
                return result!!
            }
            test("on", s.start() && !s.start())
            test("exclusive", !session().start())
            val rejected = speak(1900)
            test("rejected", !gate.accept(token, rejected) && s.busy)
            val match = speak(400)
            test("after rejection", gate.accept(token, match) &&
                match.verdict.decision?.phrase == Phrase.TULONG && match.verdict.decision?.comparisons == 3)
            test("single delivery", !gate.accept(token, match) && s.poll() == null)
            val again = speak(401)
            test("independent repeat", gate.accept(token, again) && opened == 1)
            test("calibrated and signalled", notifications.get() >= 4 && s.state == AudioSession.State.CAPTURING)
            test("limited veto", !gate.accept(token, again.copy(end = again.end+1, limited = true)))
            test("clipping veto", !gate.accept(token, again.copy(end = again.end+2, clipped = 1)))
            gate.stop()
            s.stop()
            waitFor { !s.busy }
            test("off releases", closed == 1 && s.poll() == null && !gate.enabled)
            val next = gate.begin(true,true,false)!!
            test("late result blocked", !gate.accept(token, again) && gate.valid(next))
            test("re-enable", s.start() && gate.accept(next, speak(400)))
            allowed = false
            waitFor { !s.busy }
            test("revocation", s.state == AudioSession.State.DENIED && closed == 2)
            test("no auto start", !s.start())
            test("read only", sealed.contentEquals(file.readBytes()))
        }
        file.writeBytes(sealed.copyOf(20))
        test("corrupt", runCatching { vault.personalBank() }.isFailure)
    } finally { dir.deleteRecursively() }
}
