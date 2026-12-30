package com.example.guardme

import java.io.DataInputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder

/** Synthetic host replay. Both scorers receive exactly the same emitted segment.
 * Legacy has no personal category, so it uses only the shared general and negative bank. */
fun main() {
    val input = DataInputStream(System.`in`.buffered())
    val runtime = Runtime.getRuntime()
    val legacy = mutableMapOf<String, MutableList<AcousticKeyword.Clip>>()
    val chunk = ShortArray(320)
    val sizes = intArrayOf(320, 101, 219, 13, 310, 317)
    var payload = 0
    TemplateLibrary(testOnly = true).use { bank ->
        repeat(input.readInt().also { require(it in 1..512) }) { i ->
            val slot = input.readInt()
            val bytes = ByteArray(input.readInt().also { require(it in 3200..192000 && it % 2 == 0) })
            input.readFully(bytes)
            if (slot >= 0) {
                val phrase = Phrase.entries[slot % 9]
                val group = when {
                    phrase.negative -> Category.NEGATIVE
                    slot >= 9 -> Category.PERSONAL
                    else -> Category.GENERAL
                }
                if (group != Category.PERSONAL)
                    legacy.getOrPut(phrase.label) { mutableListOf() }.add(AcousticKeyword.extract(bytes))
                Template.extract("id$i", phrase, group, "take$i", "generated",
                    Provenance.SYNTHETIC_TEST, bytes).use {
                    check(bank.add(it) == Update.OK)
                    payload += it.frameCount * 13 * 8
                }
            } else {
                var prior = "-"
                var oldNs = 0L
                var result: Decision? = null
                val stream = SpeechStream { segment ->
                    check(result == null)
                    val tick = System.nanoTime()
                    try {
                        val v = matchSegment(segment.pcm, legacy)
                        prior = if (v.status == "Acoustic candidate") v.nearest!! else v.status
                    } catch (_: AcousticKeyword.Invalid) {
                        prior = "Rejected"
                    }
                    oldNs = System.nanoTime() - tick
                    result = checkNotNull(matchSegment(segment.pcm, bank).decision)
                    segment.pcm.fill(0)
                }
                val data = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN).asShortBuffer()
                var j = 0
                while (data.hasRemaining()) {
                    val n = minOf(sizes[j++ % sizes.size], data.remaining())
                    data.get(chunk, 0, n)
                    stream.feed(chunk, n)
                }
                chunk.fill(0)
                val pad = (320 - bytes.size / 2 % 320) % 320
                if (pad > 0) stream.feed(chunk, pad)
                repeat(25) { stream.feed(chunk) }
                check(stream.samples == bytes.size / 2 + pad + 8000L)
                stream.clear()
                val d = result
                check(d?.outcome !in listOf(Outcome.CANCELLED, Outcome.ERROR))
                println(listOf(prior, oldNs, d?.outcome ?: "NONE", d?.phrase?.label ?: "-",
                    d?.comparisons ?: 0, d?.extractionNs ?: 0, d?.comparisonNs ?: 0,
                    d?.elapsedNs ?: 0, runtime.totalMemory() - runtime.freeMemory(), payload)
                    .joinToString("\t"))
            }
            bytes.fill(0)
        }
    }
    legacy.values.flatten().forEach { it.erase() }
}
