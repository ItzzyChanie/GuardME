package com.example.guardme

import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.file.Files
import java.util.UUID
import javax.crypto.KeyGenerator
import kotlin.math.PI
import kotlin.math.sin
import kotlin.random.Random

private fun tone(offset: Int, edge: Int = 0, length: Int = 9600, gain: Int = 9000,
                 noise: Int = 0, span: Int = 25): ByteArray {
    val rng = Random(42)
    val pcm = ByteBuffer.allocate((length + 12800) * 2).order(ByteOrder.LITTLE_ENDIAN)
    repeat(length + 12800) {
        val i = it - 6400
        val hz = offset + when {
            edge < 0 && i * 100 < span * length -> 1600
            edge > 0 && i * 100 >= (100 - span) * length -> 1600
            i < length / 2 -> 400
            else -> 675
        }
        val wave = if (i in 0 until length) gain * sin(2 * PI * hz * i / 16000) else 0.0
        pcm.putShort((wave + rng.nextInt(-noise, noise + 1)).toInt().toShort())
    }
    return pcm.array()
}

fun main() {
    fun test(name: String, pass: Boolean) {
        check(pass) { name }
        println("PASS exclusion $name")
    }
    val dir = Files.createTempDirectory("negative-check").toFile()
    val key = KeyGenerator.getInstance("AES").generateKey()
    fun store(name: String, word: Phrase? = null) = VoiceVault(dir.resolve(name), { key },
        { a, b -> check(a.renameTo(b)) }, {}, word)
    val vault = store("positive")
    val owner = UUID.randomUUID().toString()
    val words = Exclusions.options(Phrase.TULONG)
    val slots = words.associateWith { store(it.id, it) }
    val exclusions = Exclusions(slots)
    val queries = linkedMapOf("clean" to tone(0), "quiet" to tone(1, gain = 2800),
        "fast" to tone(1, length = 7200), "slow" to tone(1, length = 12500),
        "noise" to tone(1, noise = 60), "weak" to tone(65), "long" to tone(1, length = 27000),
        "end" to tone(1, 1), "start" to tone(1, -1), "partial" to tone(1, 1, span = 13))
    try {
        test("scope", words == listOf(Phrase.TULOG, Phrase.KULONG) &&
            Exclusions.options(Phrase.HELP) == listOf(Phrase.HELPFUL) && Exclusions.options(Phrase.FULL).isEmpty())
        val refs = listOf(-2, -1, 2).map {
            Template.extract("p$it", Phrase.TULONG, Category.PERSONAL, "r$it", "foreground",
                Provenance.PERSONAL_CONSENT, tone(it))
        }
        VoiceProfile(owner, Phrase.TULONG, 1, refs, EnrollmentMode.GUIDED).use { vault.save(it, null) }
        val original = dir.resolve("positive").readBytes()
        fun distances(pcm: ByteArray, ref: ByteArray): List<Double> {
            fun part(x: ByteArray, side: Int): AcousticKeyword.Clip {
                val f = AcousticKeyword.extract(x) { false }.frames
                val n = f.size / 3
                return AcousticKeyword.Clip(when (side) {
                    -1 -> f.copyOfRange(0, n)
                    1 -> f.copyOfRange(f.size - n, f.size)
                    else -> f
                }, 0, 600)
            }
            return listOf(0, -1, 1).map { AcousticKeyword.distance(part(pcm, it), part(ref, it)) { false } }
        }
        for ((name, pcm) in queries) {
            val d = listOf(-2, -1, 2).map { distances(pcm, tone(it)) }
            val full = d.map { it.first() }.sorted()
            println("$name min/median/mean/onset/end " +
                listOf(full.first(), full[1], full.average(), d[1][1], d[1][2]).joinToString { "%.4f".format(it) })
        }
        val outcomes = mutableListOf<Map<String, Outcome>>()
        for (size in 0..2) {
            if (size > 0) {
                val word = words[size - 1]
                Exclusions.extract(word, owner, tone(-1, if (size == 1) 1 else -1)) { false }.use {
                    exclusions.add(vault, word, it)
                    test("no overwrite $size", runCatching { exclusions.add(vault, word, it) }.isFailure)
                }
            }
            test("slots $size", exclusions.stored(words).size == size)
            vault.personalBank(exclusions)!!.use { bank ->
                val result = queries.mapValues { bank.recognize(it.value).outcome }
                println("size=$size $result")
                outcomes.add(result)
                if (size == 2) {
                    val sweep = (1..24).map { bank.recognize(tone(1, 1, span = it)) }
                    test("near tie suppressed", sweep.any {
                        it.outcome == Outcome.AMBIGUOUS && it.negative != null &&
                            it.separation!! > 0 && it.separation < AcousticKeyword.GAP
                    })
                }
                val measured = (1..8).flatMap { queries.values.map { bank.recognize(it) } }
                val times = measured.map { it.elapsedNs }.sorted()
                val compare = measured.map { it.comparisonNs }.sorted()
                val runtime = Runtime.getRuntime()
                println("refs=${size+3} n=${times.size} medianNs=${times[40]} maxNs=${times.last()} " +
                    "medianCompareNs=${compare[40]} heapUsed=${runtime.totalMemory()-runtime.freeMemory()} " +
                    "sealedBytes=${dir.listFiles()!!.sumOf { it.length() }}")
                test("cancellation $size", bank.recognize(tone(0)) { true }.outcome == Outcome.CANCELLED)
                test("continued $size", bank.recognize(tone(0)).outcome == Outcome.CANDIDATE)
            }
        }
        test("end veto", outcomes[0]["end"] == Outcome.CANDIDATE && outcomes[1]["end"] == Outcome.NEGATIVE)
        test("start veto", outcomes[0]["start"] == Outcome.CANDIDATE && outcomes[2]["start"] == Outcome.NEGATIVE)
        test("too long", outcomes.all { it["long"] != Outcome.CANDIDATE })
        test("wrong profile", runCatching {
            Exclusions.extract(words.first(), "stale", tone(4)) { false }.use { exclusions.add(vault, words.first(), it) }
        }.isFailure)
        test("cross purpose", runCatching { store("positive", words.first()).load() }.isFailure)
        val broken = dir.resolve("tulog")
        broken.writeBytes(broken.readBytes().also { it[14] = (it[14].toInt() xor 1).toByte() })
        test("corrupt blocks", runCatching { vault.personalBank(exclusions) }.isFailure)
        test("still removable", exclusions.stored(words).size == 2)
        exclusions.clear()
        test("restored", vault.personalBank(exclusions)!!.use { it.recognize(tone(0)).comparisons == 3 })
        test("positive untouched", original.contentEquals(dir.resolve("positive").readBytes()))
    } finally { dir.deleteRecursively() }
}
