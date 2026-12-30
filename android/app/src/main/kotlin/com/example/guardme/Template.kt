package com.example.guardme

import java.nio.ByteBuffer
import java.security.MessageDigest

internal enum class Provenance { PERSONAL_CONSENT, LICENSED_SPEECH, SYNTHETIC_TEST, PERSONAL_NEGATIVE }
internal enum class Validation { UNCHECKED, STRUCTURAL }
internal enum class Update { OK, INVALID, DUPLICATE, FULL, MISSING, CLOSED }
internal data class Availability(val personal: Int, val general: Int, val negative: Int) {
    val readyForComparison get() = personal == 3 || general >= 2
}

/** Opaque identifiers only. Never put names, audio, paths or a transcript in the source key.
 * Integrity is for corruption detection. A future store must authenticate its entire payload. */
internal data class Template(
    val id: String, val phraseId: String, val category: Category, val language: String,
    val recording: String, val source: String, val provenance: Provenance,
    val samples: Int, val frameCount: Int, val frames: Array<DoubleArray>,
    val pcmHash: String, val featureHash: String, val integrity: String,
    val version: Int = VERSION, val rate: Int = 16000,
    val validation: Validation = Validation.STRUCTURAL
) : AutoCloseable {
    val durationMs get() = samples / 16.0
    override fun toString() = "Template(redacted)"
    override fun close() = frames.forEach { it.fill(0.0) }

    companion object {
        const val VERSION = 1 // 1F front end, 13 normalized coefficients, 25/10 ms
        const val MAX_FRAMES = 598
        private val key = Regex("[A-Za-z0-9_.-]{1,80}")
        private val digestPattern = Regex("[0-9a-f]{64}")
        private fun digest(data: ByteArray): String =
            MessageDigest.getInstance("SHA-256").digest(data).joinToString("") {
                (it.toInt() and 255).toString(16).padStart(2, '0')
            }

        private fun fingerprint(rows: Array<DoubleArray>): String {
            val b = ByteBuffer.allocate(rows.size * 13 * 8)
            return try {
                for (row in rows) for (v in row) b.putDouble(v)
                digest(b.array())
            } finally { b.array().fill(0) }
        }

        /** Caller owns PCM and must erase it. The resulting template owns the feature array. */
        fun extract(id: String, phrase: Phrase, category: Category, recording: String,
                    source: String, provenance: Provenance, pcm: ByteArray,
                    cancelled: () -> Boolean = { false }): Template {
            require(pcm.size in 3200..192000 && pcm.size % 2 == 0)
            val clip = AcousticKeyword.extractChecked(pcm, category == Category.PERSONAL ||
                provenance == Provenance.PERSONAL_NEGATIVE, cancelled)
            try {
                val t = Template(id, phrase.id, category, phrase.language, recording, source,
                    provenance, pcm.size / 2, clip.frames.size, clip.frames, digest(pcm),
                    fingerprint(clip.frames), "")
                require(t.shapeValid())
                return t.copy(integrity = t.checksum())
            } catch (e: Exception) {
                clip.erase()
                throw e
            }
        }
    }

    private fun checksum() = digest(listOf(version, id, phraseId, category, language, recording,
        source, provenance, samples, rate, frameCount, pcmHash, featureHash, validation)
        .joinToString("|").toByteArray())

    private fun shapeValid(): Boolean {
        val phrase = Phrase.find(phraseId) ?: return false
        if (language != phrase.language || phrase.negative != (category == Category.NEGATIVE)) return false
        if (provenance == Provenance.PERSONAL_NEGATIVE && !phrase.negative) return false
        if (provenance != Provenance.SYNTHETIC_TEST &&
            (category == Category.PERSONAL) != (provenance == Provenance.PERSONAL_CONSENT)) return false
        return version == VERSION && rate == 16000 && validation == Validation.STRUCTURAL &&
            key.matches(id) && key.matches(recording) && key.matches(source) &&
            digestPattern.matches(pcmHash) && digestPattern.matches(featureHash) &&
            samples in 1600..96000 && frameCount in 9..MAX_FRAMES &&
            (frameCount - 1) * 160 + 400 <= samples && frames.size == frameCount &&
            frames.all { it.size == 13 }
    }

    /** Validate a bounded, privately owned copy, never an externally mutable array. */
    fun checkedCopy(testOnly: Boolean): Template? {
        if (!shapeValid() || !digestPattern.matches(integrity) ||
            (provenance == Provenance.SYNTHETIC_TEST && !testOnly)) return null
        val rows = Array(frameCount) { frames[it].copyOf(13) }
        val owned = copy(frames = rows)
        val usable = rows.count { row -> row.sumOf { it * it } in 0.999..1.001 }
        if (usable < 5 || rows.any { row -> row.any { !it.isFinite() || it !in -1.001..1.001 } } ||
            fingerprint(rows) != featureHash || owned.checksum() != integrity) {
            owned.close()
            return null
        }
        return owned
    }
}

/** Memory only. The 6C.4 implementation must seal metadata and features together before disk I/O. */
internal interface TemplateStore : AutoCloseable {
    fun add(template: Template): Update
    fun replace(template: Template): Update
    fun remove(id: String): Update
    fun availability(phrase: Phrase): Availability
    fun clear()
}

internal class TemplateLibrary(private val testOnly: Boolean = false) : TemplateStore {
    private val items = linkedMapOf<String, Template>()
    private var closed = false
    @Synchronized override fun availability(phrase: Phrase): Availability {
        val group = items.values.filter { it.phraseId == phrase.id }
        return Availability(group.count { it.category == Category.PERSONAL },
            group.count { it.category == Category.GENERAL }, group.count { it.category == Category.NEGATIVE })
    }

    @Synchronized override fun add(template: Template) = put(template, false)
    @Synchronized override fun replace(template: Template) = put(template, true)

    private fun put(t: Template, replace: Boolean): Update {
        if (closed) return Update.CLOSED
        val old = items[t.id]
        if (replace && old == null) return Update.MISSING
        if (!replace && old != null) return Update.DUPLICATE
        if (old != null && (old.phraseId != t.phraseId || old.category != t.category)) return Update.INVALID
        val entry = t.checkedCopy(testOnly) ?: return Update.INVALID
        val group = items.values.filter { it !== old }
        val result = when {
            group.any { it.recording == t.recording || it.featureHash == t.featureHash ||
                it.pcmHash == t.pcmHash } -> Update.DUPLICATE
            group.count { it.category == t.category && it.phraseId == t.phraseId } >= 3 -> Update.FULL
            else -> Update.OK
        }
        if (result == Update.OK) {
            items[t.id] = entry
            old?.close()
        } else entry.close()
        return result
    }

    @Synchronized override fun remove(id: String): Update {
        if (closed) return Update.CLOSED
        val removed = items.remove(id) ?: return Update.MISSING
        removed.close()
        return Update.OK
    }

    @Synchronized override fun clear() {
        items.values.forEach { it.close() }
        items.clear()
    }

    @Synchronized override fun close() {
        clear()
        closed = true
    }

    /** Worker-only. Pin the bank for a decision so removal cannot erase a live comparison.
     * A target ID requests an exact-label enrollment preflight using only general and
     * negative references. A candidate is never an enrollment approval. */
    @Synchronized fun recognize(pcm: ByteArray, target: String? = null,
                               cancelled: () -> Boolean = { false }): Decision =
        score(pcm, target, null, cancelled)

    // Negative benchmark result retained for reproducibility. Not a device fallback.
    @Synchronized fun syntheticFilterTrial(pcm: ByteArray): Decision {
        require(testOnly)
        return score(pcm, null, null, { false }, true)
    }

    @Synchronized fun preflight(t: Template, cancelled: () -> Boolean): Decision =
        score(null, t.phraseId, t, cancelled)

    private fun score(pcm: ByteArray?, target: String?, prepared: Template?,
                      cancelled: () -> Boolean, syntheticFilter: Boolean = false): Decision {
        val start = System.nanoTime()
        var extraction = 0L
        var comparison = 0L
        var count = 0
        fun finish(result: Decision): Decision {
            val current = if (cancelled()) Decision(Outcome.CANCELLED) else result
            return current.copy(comparisons = count, extractionNs = extraction,
                comparisonNs = comparison, elapsedNs = System.nanoTime() - start)
        }
        if (cancelled()) return finish(Decision(Outcome.CANCELLED))
        if (closed) return finish(Decision(Outcome.ERROR))
        if (target != null && Phrase.find(target)?.enrollmentEligible != true)
            return finish(Decision(Outcome.UNSUPPORTED))
        val groups = items.values.groupBy { Phrase.find(it.phraseId)!! to it.category }
            .filter { (key, group) ->
                when (key.second) {
                    Category.GENERAL -> group.size >= 2
                    Category.PERSONAL -> group.size == 3 && target == null
                    Category.NEGATIVE -> true
                }
            }
        if (groups.keys.none { !it.first.negative && (target == null || it.first.id == target) })
            return finish(Decision(Outcome.NO_REFERENCES))
        if (pcm != null && (pcm.size !in 3200..192000 || pcm.size % 2 != 0)) return finish(Decision(Outcome.QUALITY))

        val result = try {
            val tick = System.nanoTime()
            val query = try {
                if (prepared == null) AcousticKeyword.features(requireNotNull(pcm), false, syntheticFilter && testOnly, cancelled)
                else AcousticKeyword.Clip(prepared.frames, 0, prepared.frameCount * 10 + 15)
            }
                finally { extraction = System.nanoTime() - tick }
            val dtwStart = System.nanoTime()
            try {
                val scores = groups.map { (key, refs) ->
                    val distances = refs.map {
                        if (cancelled()) throw AcousticKeyword.Invalid("cancelled")
                        count++
                        val clip = AcousticKeyword.Clip(it.frames, 0, (it.frameCount-1)*10 + 25)
                        AcousticKeyword.distance(query, clip, cancelled)
                    }.sorted()
                    Score(key.first, key.second, distances[if (key.first.negative) 0 else 1])
                }.filter { it.value.isFinite() }
                decide(scores, target)
            } finally {
                if (prepared == null) query.erase()
                comparison = System.nanoTime() - dtwStart
            }
        } catch (e: AcousticKeyword.Invalid) {
            Decision(if (e.reason == "cancelled") Outcome.CANCELLED else Outcome.QUALITY)
        } catch (_: Exception) {
            Decision(Outcome.ERROR)
        }
        return finish(result)
    }

    private data class Score(val phrase: Phrase, val category: Category, val value: Double)

    private fun decide(scores: List<Score>, target: String?): Decision {
        val negative = scores.filter { it.phrase.negative }.minByOrNull { it.value }
        val positive = scores.filterNot { it.phrase.negative }
            .sortedWith(compareBy<Score> { it.value }.thenBy { it.category != Category.PERSONAL })
        val best = positive.firstOrNull()
        if (negative != null && negative.value <= negative.phrase.limit &&
            (best == null || negative.value <= best.value)) {
            return Decision(Outcome.NEGATIVE, negative.phrase, negative.category, negative.value,
                best?.value, negative.value, best?.let { it.value - negative.value })
        }
        if (best == null) return Decision(Outcome.UNKNOWN, negative = negative?.value)
        val rival = positive.firstOrNull { if (target == null) it.phrase.family != best.phrase.family
            else it.phrase != best.phrase }
        val gap = listOfNotNull(rival?.value, negative?.value).minOrNull()?.minus(best.value)
        val outcome = when {
            best.value > best.phrase.limit -> Outcome.UNKNOWN
            gap != null && gap < best.phrase.margin -> Outcome.AMBIGUOUS
            target != null && best.phrase.id != target -> Outcome.MISMATCH
            else -> Outcome.CANDIDATE
        }
        return Decision(outcome, best.phrase, best.category, best.value,
            rival?.value, negative?.value, gap)
    }
}
