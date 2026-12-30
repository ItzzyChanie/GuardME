package com.example.guardme

import java.io.DataInputStream

// Local JVM adapter. Only length-bounded PCM enters the matcher.
fun main() {
    val stream = DataInputStream(System.`in`.buffered())
    val start = System.nanoTime()
    val engine = AcousticKeyword
    val refs = mutableMapOf<String, MutableList<AcousticKeyword.Clip>>()
    val labels = engine.labels + engine.negatives
    val init = System.nanoTime() - start
    try {
        repeat(stream.readInt().also { require(it in 1..512) }) {
            val index = stream.readInt()
            val data = ByteArray(stream.readInt().also { require(it in 3200..384000) })
            stream.readFully(data)
            val begin = System.nanoTime()
            try {
                val clip = engine.extract(data)
                if (index >= 0) {
                    val group = refs.getOrPut(labels[index]) { mutableListOf() }
                    require(group.size < 3)
                    group.add(clip)
                } else {
                    val verdict = try { engine.compareBank(clip, refs) } finally { clip.erase() }
                    emit(verdict, begin, init)
                }
            } catch (e: AcousticKeyword.Invalid) {
                require(index < 0 && e.reason in setOf("weak", "short", "noise"))
                emit(AcousticKeyword.Verdict(null, null, null, "Rejected", e.reason), begin, init)
            } finally { data.fill(0) }
        }
    } finally { refs.values.forEach { group -> group.forEach { it.erase() } } }
}

private fun emit(v: AcousticKeyword.Verdict, begin: Long, init: Long) {
    val elapsed = System.nanoTime() - begin
    val heap = Runtime.getRuntime().run { totalMemory() - freeMemory() }
    println(listOf(v.nearest, v.distance, v.gap, v.status, v.reason, elapsed / 1e6,
        init / 1e6, heap, AcousticKeyword.LIMIT, AcousticKeyword.GAP)
        .joinToString("\t") { it?.toString() ?: "" })
}
