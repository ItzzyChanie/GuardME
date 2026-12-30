package com.example.guardme

import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.*

/** Query by example, for isolated manual takes only. No text or language model. */
internal object AcousticKeyword {
    const val LIMIT = 0.32
    const val GAP = 0.055
    val labels = Phrase.entries.filterNot { it.negative }.map { it.label }
    class Clip(val frames: Array<DoubleArray>, val startMs: Int, val endMs: Int) {
        fun erase() = frames.forEach { it.fill(0.0) }
    }
    class Invalid(val reason: String) : Exception()
    data class Verdict(val nearest: String?, val distance: Double?, val gap: Double?,
                       val status: String, val reason: String, val decision: Decision? = null)

    private const val FFT = 512
    private const val WINDOW = 400
    private const val HOP = 160
    private const val BANDS = 26
    private const val DIM = 13
    private val window = DoubleArray(WINDOW) { 0.54 - 0.46 * cos(2 * PI * it / (WINDOW - 1)) }
    private val real = DoubleArray(FFT / 2) { cos(2 * PI * it / FFT) }
    private val imag = DoubleArray(FFT / 2) { -sin(2 * PI * it / FFT) }
    private val bins = IntArray(BANDS + 2) {
        val hz = 780.0 * (8300.0 / 780).pow(it.toDouble() / (BANDS + 1)) - 700
        (hz * FFT / 16000).roundToInt()
    }
    private val dct = Array(DIM) { k ->
        DoubleArray(BANDS) { cos(PI * (k + 1) * (it + 0.5) / BANDS) }
    }

    private fun spectrum(x: ShortArray, start: Int, re: DoubleArray, im: DoubleArray) {
        re.fill(0.0)
        im.fill(0.0)
        for (i in 0 until WINDOW) {
            val t = start + i
            val v = x[t] - 0.97 * (if (t == 0) 0 else x[t - 1].toInt())
            re[Integer.reverse(i) ushr 23] = window[i] * v
        }
        var half = 1
        while (half < FFT) {
            val stride = FFT / (2 * half)
            for (base in 0 until FFT step (2 * half)) {
                for (j in 0 until half) {
                    val a = base + j
                    val b = a + half
                    val c = real[j * stride]
                    val s = imag[j * stride]
                    val u = c * re[b] - s * im[b]
                    val v = c * im[b] + s * re[b]
                    re[b] = re[a] - u
                    im[b] = im[a] - v
                    re[a] += u
                    im[a] += v
                }
            }
            half *= 2
        }
        for (i in 0..FFT / 2) re[i] = re[i] * re[i] + im[i] * im[i]
    }

    fun extract(pcm: ByteArray, cancelled: () -> Boolean = { false }): Clip =
        extractChecked(pcm, false, cancelled)

    fun extractChecked(pcm: ByteArray, enrollment: Boolean, cancelled: () -> Boolean): Clip =
        features(pcm, enrollment, false, cancelled)

    fun features(pcm: ByteArray, enrollment: Boolean, syntheticFilter: Boolean, cancelled: () -> Boolean): Clip {
        if (pcm.size !in 3200..384000 || pcm.size % 2 != 0) throw Invalid("invalid_audio")
        val x = ShortArray(pcm.size / 2)
        ByteBuffer.wrap(pcm).order(ByteOrder.LITTLE_ENDIAN).asShortBuffer().get(x)
        try {
            // Condition a private copy. Bound gain and leave peak headroom after DC removal.
            val dc = x.average().roundToInt()
            var peak = 0
            for (sample in x) peak = max(peak, abs(sample - dc))
            if (peak == 0) throw Invalid("weak")
            val gain = min(4.0, 30000.0 / peak)
            var crossings = 0
            for (i in x.indices) {
                x[i] = ((x[i] - dc) * gain).roundToInt().toShort()
                if (i > 0 && (x[i] < 0) != (x[i - 1] < 0)) crossings++
            }
            val levels = DoubleArray(1 + (x.size - WINDOW) / HOP) { frame ->
                if (cancelled()) throw Invalid("cancelled")
                var sum = 0.0
                var squares = 0.0
                for (i in 0 until WINDOW) {
                    val v = x[frame * HOP + i].toDouble()
                    sum += v
                    squares += v * v
                }
                // Frame variance keeps residual DC out of the envelope.
                sqrt(max(0.0, (squares - sum * sum / WINDOW) / WINDOW))
            }
            val sorted = levels.sortedArray()
            val noise = sorted[sorted.size / 6]
            // Use sustained energy instead of letting an isolated click mask quiet speech.
            val high = sorted[sorted.size - 8]
            if (high < 12.0) throw Invalid("weak")
            if (noise > high * 0.8 && crossings > x.size * 0.35) throw Invalid("noise")
            val cut = min(high * 0.35, max(high * 0.035, noise * 1.8))
            // Require sustained signal, excluding silence padding. A transient alone is insufficient.
            if (enrollment && levels.count { it >= cut } < 16) throw Invalid("short")
            var first = -1
            var last = -1
            var run = 0
            for (i in levels.indices) {
                run = if (levels[i] >= cut) run + 1 else 0
                if (run >= 5) {
                    if (first == -1) first = i - run + 1
                    last = i
                }
            }
            // Preserve pauses and later speech, never stop at the first silent gap.
            if (first < 0 || last - first < 8) throw Invalid("short")
            val low = max(0, first - 8)
            val top = min(levels.lastIndex, last + 8)
            val re = DoubleArray(FFT)
            val im = DoubleArray(FFT)
            val mel = DoubleArray(BANDS)
            // Estimate per-bin interference only from context outside detected speech.
            val bed = DoubleArray(FFT / 2 + 1)
            var count = 0
            if (syntheticFilter && noise > high * 0.01) {
                for (i in levels.indices) {
                    if (i >= first - 3 && i <= last + 3 || levels[i] > noise * 1.8) continue
                    if (cancelled()) throw Invalid("cancelled")
                    spectrum(x, i * HOP, re, im)
                    for (j in bed.indices) bed[j] += re[j]
                    if (++count == 24) break
                }
                if (count >= 8) for (j in bed.indices) bed[j] /= count.toDouble()
            }
            val mean = DoubleArray(DIM)
            val frames = Array(top - low + 1) { frame ->
                if (cancelled()) throw Invalid("cancelled")
                spectrum(x, (frame + low) * HOP, re, im)
                if (count >= 8) for (j in bed.indices) {
                    val ratio = re[j] / (re[j] + 4.0 * bed[j] + 1e-10)
                    val gain2 = ratio * ratio
                    val gain4 = gain2 * gain2
                    re[j] *= gain4 * gain4
                }
                for (k in 0 until BANDS) {
                    val a = bins[k]
                    val b = bins[k + 1]
                    val c = bins[k + 2]
                    var power = 0.0
                    for (i in a until b) power += re[i] * (i - a) / (b - a)
                    for (i in b until c) power += re[i] * (c - i) / (c - b)
                    mel[k] = ln(1.0 + power)
                }
                DoubleArray(DIM) { k ->
                    var sum = 0.0
                    for (j in mel.indices) sum += dct[k][j] * mel[j]
                    mean[k] += sum
                    sum
                }
            }
            // Remove channel bias and L2-normalize. C0 (overall energy) is excluded.
            for (row in frames) {
                var norm = 0.0
                for (k in row.indices) {
                    row[k] -= 0.7 * mean[k] / frames.size
                    norm += row[k] * row[k]
                }
                val scale = 1.0 / sqrt(max(1e-9, norm))
                for (k in row.indices) row[k] *= scale
            }
            return Clip(frames, low * 10, top * 10 + 25)
        } finally { x.fill(0) }
    }

    internal fun distance(q: Clip, r: Clip, cancelled: () -> Boolean): Double {
        val n = q.frames.size
        val m = r.frames.size
        if (max(n, m) > 2 * min(n, m)) return Double.POSITIVE_INFINITY
        var prev = DoubleArray(m + 1) { Double.POSITIVE_INFINITY }
        var curr = prev.copyOf()
        prev[0] = 0.0
        val radius = max(8, m / 5)
        for (i in 1..n) {
            if (cancelled()) throw Invalid("cancelled")
            curr.fill(Double.POSITIVE_INFINITY)
            val center = (i * m.toDouble() / n).roundToInt()
            val a = q.frames[i - 1]
            for (j in max(1, center - radius)..min(m, center + radius)) {
                val b = r.frames[j - 1]
                var dot = 0.0
                for (k in a.indices) dot += a[k] * b[k]
                val cost = (1.0 - dot).coerceIn(0.0, 2.0)
                curr[j] = min(prev[j - 1] + 2 * cost,
                    min(prev[j], curr[j - 1]) + cost + 0.08)
            }
            val swap = prev
            prev = curr
            curr = swap
        }
        return prev[m] / (n + m)
    }

    val negatives = Phrase.entries.filter { it.negative }.map { it.label }
    private fun family(label: String) = Phrase.entries.first { it.label == label }.family

    fun compare(query: Clip, references: Map<String, Clip>,
                cancelled: () -> Boolean = { false }): Verdict =
        compareBank(query, references.mapValues { listOf(it.value) }, cancelled)

    // References are supplied by the offline evaluator. Negative templates can veto,
    // never trigger. Require agreement of two takes when multiple takes are present.
    fun compareBank(query: Clip, references: Map<String, List<Clip>>,
                    cancelled: () -> Boolean = { false }): Verdict {
        if (references.isEmpty()) return Verdict(null, null, null, "Rejected", "No references")
        require(references.all { (label, clips) ->
            (label in labels || label in negatives) && clips.size in 1..3
        })
        val ranked = references.map { (label, clips) ->
            val distances = clips.map { distance(query, it, cancelled) }.sorted()
            val score = if (label in negatives) distances.first()
                        else distances[min(1, distances.lastIndex)]
            label to score
        }.filter { it.second.isFinite() }.sortedBy { it.second }
        val best = ranked.firstOrNull()
            ?: return Verdict(null, null, null, "Rejected", "Duration outside comparison range")
        val rival = ranked.firstOrNull { family(it.first) != family(best.first) }
        val gap = rival?.let { it.second - best.second }
        val (state, reason) = when {
            best.first in negatives -> "Rejected" to "Negative template closest"
            best.second > LIMIT -> "Rejected" to "Distance above limit"
            gap != null && gap < GAP -> "Ambiguous" to "Competing families too close"
            else -> "Acoustic candidate" to "Diagnostic threshold passed"
        }
        return Verdict(best.first, best.second, gap, state, reason)
    }
}
