package com.example.guardme

import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.CountDownLatch
import kotlin.concurrent.thread
import kotlin.math.PI
import kotlin.math.sin

private fun sample(hz: Int, length: Int = 9600): ByteArray {
    val buf = ByteBuffer.allocate((6400 + length) * 2).order(ByteOrder.LITTLE_ENDIAN)
    buf.position(6400)
    repeat(length) { i ->
        val f = if (i < length / 2) hz else hz + 275
        buf.putShort((9000 * sin(2 * PI * f * i / 16000)).toInt().toShort())
    }
    return buf.array()
}

fun main() {
    fun verify(label: String, condition: Boolean) {
        check(condition) { label }
        println("PASS bilingual $label")
    }
    fun ref(hz: Int, p: Phrase = Phrase.HELP, c: Category = Category.GENERAL,
            id: String = "t$hz", take: String = "r$hz") =
        Template.extract(id, p, c, take, "generated", Provenance.SYNTHETIC_TEST, sample(hz))
    val bank = TemplateLibrary(testOnly = true)
    val q = sample(400)
    fun add(hz: Int, p: Phrase = Phrase.HELP, c: Category = Category.GENERAL) {
        ref(hz, p, c).use { check(bank.add(it) == Update.OK) }
    }
    verify("unique stable IDs", Phrase.entries.distinctBy { it.id }.size == 9 &&
        Phrase.entries.all { Phrase.find(it.id) == it && !it.qualified })
    verify("five alternate forms", Phrase.FULL.family == Phrase.CONTRACTED.family &&
        Phrase.FULL.variants.size + Phrase.CONTRACTED.variants.size == 5)
    verify("negative exclusion", Phrase.entries.count { it.enrollmentEligible } == 6 &&
        AcousticKeyword.negatives == listOf("Tulog", "Kulong", "Helpful"))
    verify("empty", bank.recognize(q).outcome == Outcome.NO_REFERENCES)
    verify("unsupported", listOf("HELP", "tulog", "").all {
        bank.recognize(q, it).outcome == Outcome.UNSUPPORTED })
    val t = ref(398)
    verify("test isolation", TemplateLibrary().add(t) == Update.INVALID)
    verify("redaction", t.toString() == "Template(redacted)")
    fun reject(name: String, bad: Template) = verify(name, bank.add(bad) == Update.INVALID)
    reject("missing ID", t.copy(phraseId = ""))
    reject("unknown ID", t.copy(phraseId = "other"))
    reject("category", t.copy(category = Category.NEGATIVE))
    reject("version", t.copy(version = 2))
    reject("rate", t.copy(rate = 8000))
    reject("unchecked", t.copy(validation = Validation.UNCHECKED))
    reject("oversize", t.copy(samples = 96001))
    reject("frame limit", t.copy(frameCount = 599))
    reject("missing features", t.copy(frames = emptyArray()))
    reject("width", t.copy(frames = Array(t.frameCount) { DoubleArray(14) }))
    reject("unusable", t.copy(frames = Array(t.frameCount) { DoubleArray(13) }))
    reject("nonfinite", t.copy(frames = t.frames.copyOf().also { it[0] = DoubleArray(13) { Double.NaN } }))
    reject("feature corruption", t.copy(frames = t.frames.copyOf().also { it[0] = DoubleArray(13) }))
    reject("metadata corruption", t.copy(source = "changed"))
    verify("add", bank.add(t) == Update.OK)
    verify("duplicate ID", bank.add(t) == Update.DUPLICATE)
    verify("duplicate PCM", bank.add(ref(398, id = "other", take = "new")) == Update.DUPLICATE)
    verify("duplicate take", bank.add(ref(397, take = t.recording)) == Update.DUPLICATE)
    t.close()
    verify("single cannot win", bank.recognize(q).outcome == Outcome.NO_REFERENCES)
    add(402)
    verify("owned consensus", matchSegment(q, bank).decision?.phraseId == "help" &&
        bank.recognize(q).outcome == Outcome.CANDIDATE)
    verify("missing target", bank.recognize(q, "tulong").outcome == Outcome.NO_REFERENCES)
    verify("failed replacement atomic", bank.replace(t) == Update.INVALID &&
        bank.recognize(q).outcome == Outcome.CANDIDATE)
    verify("replace", bank.replace(ref(399, id = t.id)) == Update.OK)
    add(1800)
    verify("outlier tolerated", bank.recognize(q).outcome == Outcome.CANDIDATE)
    verify("bounded", bank.add(ref(404)) == Update.FULL)
    verify("unknown", bank.recognize(sample(3200)).outcome == Outcome.UNKNOWN)
    verify("duration ratio", bank.recognize(sample(400, 40000)).outcome == Outcome.UNKNOWN)
    verify("quality", listOf(3198, 3201, 32000, 192002).all {
        bank.recognize(ByteArray(it)).outcome == Outcome.QUALITY })
    var calls = 0
    val stopped = bank.recognize(q) { ++calls > 210 }
    verify("cancel during comparison", stopped.outcome == Outcome.CANCELLED && stopped.comparisons > 0)
    add(1799, Phrase.HELP_ME)
    add(1801, Phrase.HELP_ME)
    verify("exact mismatch", bank.recognize(q, "help_me").outcome == Outcome.MISMATCH)
    verify("exact candidate", bank.recognize(q, "help").outcome == Outcome.CANDIDATE)
    add(401, Phrase.TULONG)
    add(403, Phrase.TULONG)
    verify("competing family", bank.recognize(q).outcome == Outcome.AMBIGUOUS)
    bank.clear()
    add(399, Phrase.CONTRACTED)
    add(401, Phrase.CONTRACTED)
    add(398, Phrase.FULL)
    add(402, Phrase.FULL)
    verify("family pooling", bank.recognize(q).outcome == Outcome.CANDIDATE)
    verify("strict variant", bank.recognize(q, Phrase.FULL.id).outcome != Outcome.CANDIDATE)
    bank.clear()
    add(399)
    add(402)
    Template.extract("t401", Phrase.TULOG, Category.NEGATIVE, "negative", "generated",
        Provenance.SYNTHETIC_TEST, sample(400, 9610)).use { check(bank.add(it) == Update.OK) }
    val veto = bank.recognize(q)
    verify("negative veto ${veto.outcome}", veto.outcome == Outcome.NEGATIVE)
    verify("remove", bank.remove("t401") == Update.OK && bank.remove("t401") == Update.MISSING)
    bank.clear()
    add(397, c = Category.PERSONAL)
    add(399, c = Category.PERSONAL)
    verify("personal incomplete", bank.recognize(q).outcome == Outcome.NO_REFERENCES)
    add(401, c = Category.PERSONAL)
    verify("personal cannot validate itself", bank.recognize(q, "help").outcome == Outcome.NO_REFERENCES)
    add(1801, Phrase.TULONG)
    add(1799, Phrase.TULONG)
    verify("hybrid", bank.recognize(q).category == Category.PERSONAL &&
        bank.recognize(sample(1800)).category == Category.GENERAL)
    bank.clear()
    val start = CountDownLatch(1)
    val results = arrayOfNulls<Update>(8)
    results.indices.map { i -> thread {
        val entry = ref(410 + i)
        start.await()
        results[i] = bank.add(entry)
    } }.also { start.countDown() }.forEach { it.join() }
    verify("concurrent cap", results.count { it == Update.OK } == 3 &&
        results.count { it == Update.FULL } == 5 && bank.availability(Phrase.HELP).general == 3)
    bank.close()
    verify("closed", bank.recognize(q).outcome == Outcome.ERROR && bank.add(t) == Update.CLOSED)
}
