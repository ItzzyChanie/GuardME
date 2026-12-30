package com.example.guardme

import java.io.DataInputStream
import java.lang.management.ManagementFactory
import java.nio.ByteBuffer
import java.nio.ByteOrder

/** Host-only virtual clock. Replay identical WAV payloads in order, without sleeping. */
fun main() {
    val input = DataInputStream(System.`in`.buffered())
    val cpu = ManagementFactory.getThreadMXBean()
    fun cpuNs() = if (cpu.isCurrentThreadCpuTimeSupported && cpu.isThreadCpuTimeEnabled)
        cpu.currentThreadCpuTime else -1L
    val references = mutableMapOf<String, List<AcousticKeyword.Clip>>()
    val chunk = ShortArray(320)
    val sizes = intArrayOf(320, 101, 219, 13, 310, 317)
    val runtime = Runtime.getRuntime()
    try {
        repeat(input.readInt().also { require(it in 1..512) }) {
            val ref = input.readInt()
            val bytes = ByteArray(input.readInt().also { require(it in 3200..384000 && it % 2 == 0) })
            input.readFully(bytes)
            try {
                if (ref >= 0) {
                    val label = AcousticKeyword.labels[ref]
                    require(label !in references)
                    references[label] = listOf(AcousticKeyword.extract(bytes))
                } else {
                    var count = 0
                    var ready = 0L
                    var beginSample = 0L
                    var endSample = 0L
                    var matchNs = 0L
                    var prediction = "No segment"
                    val started = System.nanoTime()
                    val stream = SpeechStream { segment ->
                        count++
                        val tick = System.nanoTime()
                        try {
                            ready = segment.ready
                            beginSample = segment.start
                            endSample = segment.end
                            val result = matchSegment(segment.pcm, references)
                            prediction = if (result.status == "Acoustic candidate") result.nearest!!
                                         else result.status
                        } catch (e: AcousticKeyword.Invalid) {
                            prediction = "Rejected"
                        } finally {
                            segment.pcm.fill(0)
                            matchNs += System.nanoTime() - tick
                        }
                    }
                    val initNs = System.nanoTime() - started
                    val data = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN).asShortBuffer()
                    var index = 0
                    val cpuStart = cpuNs()
                    val tick = System.nanoTime()
                    try {
                        while (data.hasRemaining()) {
                            val n = minOf(sizes[index++ % sizes.size], data.remaining())
                            data.get(chunk, 0, n)
                            stream.feed(chunk, n)
                        }
                        // Half a second of virtual quiet to allow the endpoint to arrive.
                        chunk.fill(0)
                        val pad = (320 - bytes.size / 2 % 320) % 320
                        if (pad != 0) stream.feed(chunk, pad)
                        repeat(25) { stream.feed(chunk) }
                        val elapsed = System.nanoTime() - tick
                        val cpuTime = if (cpuStart < 0) -1 else cpuNs() - cpuStart
                        val missing = bytes.size / 2 + pad + 8000 - stream.samples
                        val heap = runtime.totalMemory() - runtime.freeMemory()
                        println(listOf(prediction, count, beginSample, endSample, ready, initNs,
                            stream.samples/320, elapsed-matchNs, matchNs, cpuTime, heap, missing)
                            .joinToString("\t"))
                    } finally {
                        chunk.fill(0)
                        stream.clear()
                    }
                }
            } finally { bytes.fill(0) }
        }
    } finally { references.values.flatten().forEach { it.erase() } }
}
