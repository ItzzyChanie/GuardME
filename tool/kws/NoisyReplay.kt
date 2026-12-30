package com.example.guardme

import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.*
import kotlin.random.Random

// Local synthetic voices only. No GuardME profile or human recording input.
private fun readTone(name: String): ShortArray {
    val raw = File("build/noise/$name.pcm").readBytes()
    return ShortArray(raw.size / 2).also {
        ByteBuffer.wrap(raw).order(ByteOrder.LITTLE_ENDIAN).asShortBuffer().get(it)
    }
}
private fun bytes(data: ShortArray): ByteArray {
    val b = ByteBuffer.allocate(data.size * 2).order(ByteOrder.LITTLE_ENDIAN)
    b.asShortBuffer().put(data)
    return b.array()
}
private fun rms(x: DoubleArray) = sqrt(x.sumOf { it * it } / x.size)

fun main(args: Array<String>) {
    val people = readTone("people")
    val street = readTone("street")
    val mode = args.getOrNull(2) ?: "combined"
    val cpu = java.lang.management.ManagementFactory.getThreadMXBean()
    val times = mutableListOf<Long>()
    val latencies = mutableListOf<Long>()
    var cpuNs = 0L
    var noiseSegments = 0
    val words = listOf(Phrase.TULONG, Phrase.TULOG, Phrase.KULONG)
    TemplateLibrary(testOnly = true).use { bank ->
        for (word in words) for (speed in if (word.negative) listOf(0) else listOf(-2, 0, 2)) {
            val key = word.label + speed
            val ref = readTone(key)
            if ("room" in args) {
                // Low steady floor for synthetic enrollment, independent of query noise.
                val rng = Random(key.hashCode())
                val scale = rms(DoubleArray(ref.size) { ref[it].toDouble() }) * sqrt(3.0) / 100.0
                for (i in ref.indices) ref[i] = (ref[i] + rng.nextDouble(-scale,scale)).roundToInt()
                    .coerceIn(-32768,32767).toShort()
            }
            Template.extract(key, word, if (word.negative) Category.NEGATIVE else Category.PERSONAL,
                key, "sapi", Provenance.SYNTHETIC_TEST, bytes(ref)).use { check(bank.add(it) == Update.OK) }
        }
        for (scene in listOf("clean","fan","wind","road","river","city","people","tv","mixed","rumble")) {
            for (snr in if (scene == "clean") listOf(100) else listOf(24, 15, 9, 3)) {
                // Target detections, false activations, ambiguities, caps and empty trials.
                val totals = IntArray(5)
                val outcomes = mutableListOf<String>()
                for (word in words + listOf(null)) for (speed in listOf(-1, 1)) {
                    val voice = readTone((word ?: Phrase.TULONG).label + speed)
                    val strength = rms(DoubleArray(voice.size) { voice[it].toDouble() })
                    val rng = Random(args.firstOrNull()?.toInt() ?: 74)
                    var low = 0.0
                    var mid = 0.0
                    val noise = DoubleArray(if ("late" in args) 168000 else 80000) {
                        val t = it / 16000.0
                        val w = rng.nextDouble(-1.0,1.0)
                        low = 0.97 * low + 0.03 * w
                        mid = 0.7 * mid + 0.3 * w
                        val talk = (people[it % people.size] + street[(it + 3500) % street.size]) / 4000.0
                        when (scene) {
                            "fan" -> sin(2*PI*120*t) + 0.3*sin(2*PI*240*t) + 0.3*mid
                            "wind" -> low * (1.2 + sin(7*t))
                            "road" -> (low + 0.12*mid) * (1.5 + sin(2*t))
                            "river" -> mid + 0.3*w
                            "tv" -> street[it % street.size] / 4000.0 + 0.04*sin(2*PI*350*t)
                            "mixed" -> talk + 0.5*sin(2*PI*120*t) + 0.2*mid
                            "rumble" -> sin(2*PI*70*t) + 0.4*sin(2*PI*95*t)
                            "people" -> talk
                            "city" -> low + 0.12*mid + 0.1*talk + 0.04*sin(2*PI*470*t)
                            else -> 0.0
                        }
                    }
                    val gain = strength * 10.0.pow(-snr / 20.0) / max(1e-8,rms(noise))
                    val start = if ("late" in args) (if (speed > 0) 119040 else 46400)
                        else (if (speed > 0) 26400 else 20480) + if ("validation" in args) 8800 else 0
                    val data = ShortArray(noise.size) {
                        val speech = if (word != null) voice.getOrNull(it-start)?.toInt() ?: 0 else 0
                        if ("late" in args && it < 8000) 0 else (speech+gain*noise[it]).roundToInt().coerceIn(-32768,32767).toShort()
                    }
                    val results = mutableListOf<String>()
                    val before = cpu.currentThreadCpuTime
                    if (mode == "highpass") {
                        var last = 0.0
                        var y = 0.0
                        for (i in data.indices) {
                            val v = data[i].toDouble()
                            y = 0.95*(y + v - last)
                            last = v
                            data[i] = y.roundToInt().coerceIn(-32768,32767).toShort()
                        }
                    }
                    var detected = false
                    SpeechStream(enrollment=true, monitoring=true,
                        adaptive = mode in listOf("adaptive","combined","boundary"),
                        isolate = mode in listOf("isolate","combined","boundary"),
                        boundary = mode == "boundary") { segment ->
                        if (word == null) noiseSegments++
                        val tick = System.nanoTime()
                        val decision = if (mode == "spectral") bank.syntheticFilterTrial(segment.pcm)
                            else bank.recognize(segment.pcm)
                        times.add(System.nanoTime()-tick)
                        latencies.add((segment.ready-segment.end)/16 + 160)
                        segment.pcm.fill(0)
                        val outcome = if (segment.limited || segment.clipped > 0) "X" else decision.outcome.name.take(1)
                        results.add(outcome)
                        if (outcome == "C") {
                            if (!detected && word == Phrase.TULONG && segment.start < start + voice.size && segment.end > start) {
                                totals[0]++
                                detected = true
                            }
                            else totals[1]++
                        }
                        if (outcome == "A") totals[2]++
                        if (outcome == "X") totals[3]++
                    }.feed(data)
                    cpuNs += cpu.currentThreadCpuTime - before
                    if (results.isEmpty()) totals[4]++
                    outcomes.add(results.joinToString("").ifEmpty { "-" })
                }
                println("$scene $snr ${totals.joinToString(" ")} ${outcomes.joinToString(" ")}")
            }
        }
        times.sort()
        latencies.sort()
        val runtime = Runtime.getRuntime()
        println("$mode cpuMs=${cpuNs/1000000} calls=${times.size} noise=$noiseSegments " +
            "medianUs=${times[times.size/2]/1000} maxUs=${times.last()/1000} " +
            "endpointMs=${latencies[latencies.size/2]} heap=${runtime.totalMemory()-runtime.freeMemory()}")
    }
}
