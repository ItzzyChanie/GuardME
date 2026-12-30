package com.example.guardme

import kotlin.math.*

fun main() {
    fun tone(hz: Int, size: Int = 9600): ByteArray {
        val pcm = ByteArray((size + 6400) * 2)
        for (i in 0 until size) {
            val freq = if (i < size / 2) hz else hz + 300
            val value = (12000 * sin(2 * PI * freq * i / 16000)).toInt()
            pcm[6400 + i * 2] = value.toByte()
            pcm[6401 + i * 2] = (value shr 8).toByte()
        }
        return pcm
    }
    val engine = AcousticKeyword
    fun invalid(reason: String, action: () -> Unit) {
        try { action(); error("Expected rejection") }
        catch (e: AcousticKeyword.Invalid) { check(e.reason == reason) }
    }
    invalid("weak") { engine.extract(ByteArray(16000)) }
    invalid("invalid_audio") { engine.extract(ByteArray(3201)) }
    invalid("invalid_audio") { engine.extract(ByteArray(384002)) }
    invalid("cancelled") { engine.extract(tone(400)) { true } }
    val clip = engine.extract(tone(400))
    check(clip.startMs in 80..130 && clip.endMs in 870..930)
    val refs = mapOf("Help" to clip, "Tulong" to engine.extract(tone(2300)))
    check(engine.compare(clip, emptyMap()).status == "Rejected")
    check(engine.compare(clip, refs).distance!! < 1e-6)
    check(engine.compare(clip, refs + ("Tulong" to clip)).status == "Ambiguous")
    check(engine.compare(engine.extract(tone(400, 32000)), refs).status == "Rejected")
    check(engine.compare(engine.extract(tone(3800)), refs).status == "Rejected")
    for (size in listOf(8000, 11200)) {
        val verdict = engine.compare(engine.extract(tone(400, size)), refs)
        check(verdict.nearest == "Help" && verdict.status == "Acoustic candidate") { verdict }
    }
    invalid("cancelled") { engine.compare(clip, refs) { true } }
    // Controlled signals verify segmentation and decisions only.
    val clean = tone(400)
    val quiet = java.nio.ByteBuffer.wrap(clean.copyOf()).order(java.nio.ByteOrder.LITTLE_ENDIAN)
    for (i in clean.indices step 2) quiet.putShort(i, (1500 + quiet.getShort(i) / 100).toShort())
    quiet.putShort(100, 31000)
    val original = quiet.array().copyOf()
    val faint = engine.extract(quiet.array())
    check(quiet.array().contentEquals(original))
    check(faint.startMs in 80..130 && faint.endMs in 870..930)
    val paused = engine.extract(clean + ByteArray(3200) + tone(500))
    check(paused.startMs < 140 && paused.endMs > 1900)
    invalid("weak") { engine.extract(ByteArray(32000) { 8 }) }
    invalid("noise") { engine.extract(kotlin.random.Random(617).nextBytes(32000)) }
    val equivalent = mapOf(engine.labels[4] to clip, engine.labels[5] to clip)
    check(engine.compare(clip, equivalent).status == "Acoustic candidate")
    check(engine.compare(clip, equivalent + ("Help" to clip)).status == "Ambiguous")
    for (negative in engine.negatives) {
        check(engine.compare(clip, refs + (negative to clip)).status != "Acoustic candidate")
        check(engine.compare(clip, mapOf(negative to clip)).status == "Rejected")
    }
    val close = engine.extract(tone(400, 9800))
    val far = engine.extract(tone(3800))
    check(engine.compareBank(clip, mapOf("Help" to listOf(clip, far))).status == "Rejected")
    check(engine.compareBank(clip, mapOf("Help" to listOf(clip, far, close))).status == "Acoustic candidate")
    check(runCatching { engine.compare(clip, mapOf("Other" to clip)) }.isFailure)
    check(runCatching { engine.compareBank(clip, mapOf("Help" to List(4) { clip })) }.isFailure)
    clip.erase()
    check(clip.frames.all { row -> row.all { it == 0.0 } })
}