package com.example.guardme

import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.file.Files
import java.nio.file.StandardCopyOption.*
import javax.crypto.KeyGenerator
import kotlin.math.*
import kotlin.concurrent.thread

private fun tone(hz: Int): ByteArray {
    val buf = ByteBuffer.allocate(32000).order(ByteOrder.LITTLE_ENDIAN)
    buf.position(6400)
    repeat(9600) { i ->
        val f = if (i < 4800) hz else hz + 275
        buf.putShort((9000 * sin(2 * PI * f * i / 16000)).toInt().toShort())
    }
    return buf.array()
}

fun main() {
    fun verify(name: String, ok: Boolean) {
        check(ok) { name }
        println("PASS enrollment $name")
    }
    val dir = Files.createTempDirectory("voice-test").toFile()
    val file = File(dir, "profile")
    fun generate() = KeyGenerator.getInstance("AES").generateKey()
    val original = generate()
    var key = original
    var missing = false
    var fail = false
    var deleted = false
    fun vault() = VoiceVault(file, { check(!missing); key }, { a, b ->
        check(!fail)
        Files.move(a.toPath(), b.toPath(), ATOMIC_MOVE, REPLACE_EXISTING)
    }, { deleted = true })
    val bank = TemplateLibrary(testOnly = true)
    val draft = EnrollmentDraft(Phrase.HELP, bank)
    fun eval(hz: Int) = draft.evaluate(tone(hz)) { false }.outcome
    fun add(hz: Int, p: Phrase) {
        Template.extract("id$hz", p, Category.GENERAL, "take$hz", "generated",
            Provenance.SYNTHETIC_TEST, tone(hz)).use { check(bank.add(it) == Update.OK) }
    }
    try {
        verify("unavailable", eval(400) == Outcome.NO_REFERENCES && !draft.finish(true))
        add(398, Phrase.HELP)
        add(402, Phrase.HELP)
        add(1799, Phrase.TULONG)
        add(1801, Phrase.TULONG)
        verify("empty", draft.evaluate(ByteArray(0)) { false }.outcome == Outcome.QUALITY)
        verify("silence", draft.evaluate(ByteArray(32000)) { false }.outcome == Outcome.QUALITY)
        verify("cancel", draft.evaluate(tone(400)) { true }.outcome == Outcome.CANCELLED)
        verify("interrupted", eval(400) == Outcome.CANDIDATE && !draft.finish(false) && draft.count == 0)
        verify("first", eval(400) == Outcome.CANDIDATE && draft.finish(true) && draft.count == 1)
        verify("no repeated submit", !draft.finish(true) && eval(400) == Outcome.QUALITY)
        verify("mismatch", eval(1800) == Outcome.MISMATCH && !draft.finish(true) && draft.count == 1)
        verify("partial blocked", runCatching { draft.save(vault(), null) }.isFailure && !file.exists())
        verify("second", eval(399) == Outcome.CANDIDATE && draft.finish(true) && draft.count == 2)
        verify("third", eval(401) == Outcome.CANDIDATE && draft.finish(true) && draft.count == 3)
        verify("fourth blocked", eval(403) == Outcome.CANCELLED)
        draft.save(vault(), null)
        val saved = file.readBytes()
        val id = vault().load()!!.use { it.id }
        verify("encrypted", !saved.toString(Charsets.ISO_8859_1).contains("foreground") &&
            !saved.toString(Charsets.ISO_8859_1).contains(id))
        vault().load()!!.use { p ->
            verify("restored", p.mode == EnrollmentMode.EXACT && p.id == id && p.phrase == Phrase.HELP && p.takes.size == 3)
            val bad = p.takes.map { it.copy(version = 123) }
            verify("incompatible", runCatching {
                vault().save(VoiceProfile(id, p.phrase, p.created, bad), id)
            }.isFailure)
            verify("wrong phrase", runCatching {
                vault().save(VoiceProfile(id, Phrase.TULONG, p.created, p.takes), id)
            }.isFailure)
        }
        file.writeBytes(saved.clone().also { it[20]++ })
        verify("tamper", runCatching { vault().load() }.isFailure)
        file.writeBytes(saved.copyOf(18))
        verify("truncation", runCatching { vault().load() }.isFailure)
        file.writeBytes(saved)
        missing = true
        verify("missing key", runCatching { vault().load() }.isFailure)
        missing = false
        key = generate()
        verify("wrong key", runCatching { vault().load() }.isFailure)
        key = original
        fail = true
        verify("failed replace", runCatching { draft.save(vault(), id) }.isFailure &&
            saved.contentEquals(file.readBytes()))
        fail = false
        File(dir, "profile.pending").writeBytes(saved.copyOf(17))
        verify("restart", vault().load()!!.use { it.id == id } && dir.list()!!.size == 1)
        val results = BooleanArray(2)
        results.indices.map { i -> thread {
            results[i] = runCatching { draft.save(vault(), id) }.isSuccess
        } }.forEach { it.join() }
        val next = vault().load()!!.use { it.id }
        verify("atomic competing saves", results.count { it } == 1 && next != id)
        vault().delete()
        verify("delete", deleted && vault().load() == null && !file.exists())
        verify("stale replacement", runCatching { draft.save(vault(), next) }.isFailure)
        draft.close()
        verify("reset", draft.count == 0 && eval(401) == Outcome.CANCELLED)
        val fresh = EnrollmentDraft(Phrase.HELP, bank)
        val samples = ByteBuffer.wrap(tone(400) + ByteArray(32000)).order(ByteOrder.LITTLE_ENDIAN).asShortBuffer()
        var released = false
        val session = AudioSession({ object : AudioSession.Input {
            override fun open() {}
            override fun close() { released = true }
            override fun read(dst: ShortArray): Int {
                val n = min(dst.size, samples.remaining())
                samples.get(dst, 0, n)
                return n
            }
        } }, { true }) { pcm, stop -> fresh.evaluate(pcm, stop).asVerdict() }
        session.singleTake = true
        check(session.start())
        val end = System.nanoTime() + 5000000000L
        while (session.busy && System.nanoTime() < end) Thread.sleep(5)
        verify("one shot", released && !session.busy &&
            session.poll()?.verdict?.decision?.outcome == Outcome.CANDIDATE &&
            session.poll() == null && fresh.finish(true))
        add(397, Phrase.GUARD)
        add(403, Phrase.GUARD)
        verify("ambiguous", fresh.evaluate(tone(401)) { false }.outcome == Outcome.AMBIGUOUS &&
            !fresh.finish(true) && fresh.count == 1)
        fresh.close()

        TemplateLibrary().use { empty ->
            EnrollmentDraft(Phrase.TULONG, empty, EnrollmentMode.GUIDED).use { guided ->
                fun take(hz: Int) = guided.evaluate(tone(hz)) { false }.outcome
                verify("guided short", guided.evaluate(tone(400).also { it.fill(0, 8400) }) {
                    false
                }.outcome == Outcome.QUALITY)
                verify("guided silence", guided.evaluate(ByteArray(32000)) { false }.outcome == Outcome.QUALITY)
                verify("guided first", take(400) == Outcome.CANDIDATE && guided.needsConfirmation)
                verify("no implicit confirmation", !guided.finish(true) && guided.count == 0)
                verify("pending blocks repeat", take(400) == Outcome.CANCELLED)
                verify("discard", !guided.finish(false) && !guided.needsConfirmation)
                verify("confirm", take(400) == Outcome.CANDIDATE && guided.finish(true, true) &&
                    guided.count == 1 && !guided.finish(true, true))
                verify("guided duplicate", take(400) == Outcome.QUALITY)
                verify("guided inconsistent", take(1800) == Outcome.AMBIGUOUS &&
                    !guided.finish(true) && guided.count == 1)
                verify("guided second", take(399) == Outcome.CANDIDATE && guided.finish(true))
                verify("requires both", !guided.consistent(listOf(0.01, 0.321)) &&
                    !guided.consistent(listOf(0.1)) && !guided.consistent(listOf(0.4, 0.01)))
                verify("guided interrupted", take(402) == Outcome.CANDIDATE &&
                    !guided.finish(false) && guided.count == 2)
                verify("guided third", take(401) == Outcome.CANDIDATE && guided.finish(true) && guided.count == 3)
                guided.save(vault(), null)
                val profile = vault().load()!!.use {
                    verify("guided persisted", it.mode == EnrollmentMode.GUIDED &&
                        it.phrase == Phrase.TULONG && it.takes.size == 3)
                    it.id
                }
                verify("sealed classification", !file.readBytes().toString(Charsets.ISO_8859_1)
                    .contains("complete.guided"))
                fail = true
                verify("guided failed replacement", runCatching { guided.save(vault(), profile) }.isFailure &&
                    vault().load()!!.use { it.id == profile })
                fail = false
                guided.save(vault(), profile)
                verify("guided replacement", vault().load()!!.use {
                    it.id != profile && it.mode == EnrollmentMode.GUIDED
                })
                vault().delete()
            }
        }
    } finally {
        bank.close()
        draft.close()
        dir.deleteRecursively()
    }
}
