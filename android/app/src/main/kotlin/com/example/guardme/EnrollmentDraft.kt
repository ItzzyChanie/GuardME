package com.example.guardme

import java.util.UUID

/** Worker stages one candidate. Only the foreground owner can accept it after
 * permission, clipping, cancellation and session lifetime have been checked. */
internal class EnrollmentDraft(val phrase: Phrase, private val references: TemplateLibrary,
                               val mode: EnrollmentMode = EnrollmentMode.EXACT) : AutoCloseable {
    private val accepted = mutableListOf<Template>()
    private var pending: Template? = null
    private var closed = false
    val count get() = accepted.size

    val needsConfirmation get() = mode == EnrollmentMode.GUIDED && count == 0 && pending != null

    init { require(phrase.enrollmentEligible) }

    @Synchronized fun evaluate(pcm: ByteArray, cancelled: () -> Boolean): Decision {
        if (closed || count == 3 || pending != null || cancelled()) return Decision(Outcome.CANCELLED)
        val id = UUID.randomUUID().toString()
        val t = try {
            Template.extract(id, phrase, Category.PERSONAL, id, "foreground",
                Provenance.PERSONAL_CONSENT, pcm, cancelled)
        } catch (_: AcousticKeyword.Invalid) {
            return Decision(if (cancelled()) Outcome.CANCELLED else Outcome.QUALITY)
        } catch (_: IllegalArgumentException) { return Decision(Outcome.QUALITY) }
        try {
            if (accepted.any { it.featureHash == t.featureHash || it.pcmHash == t.pcmHash })
                return Decision(Outcome.QUALITY)
            val d = if (mode == EnrollmentMode.EXACT) references.preflight(t, cancelled)
                else Decision(Outcome.CANDIDATE, phrase, Category.PERSONAL)
            if (d.outcome != Outcome.CANDIDATE || d.phrase != phrase) return d
            fun clip(x: Template) = AcousticKeyword.Clip(x.frames, 0, x.frameCount * 10 + 15)
            // A third take must pass both comparisons. The first pair already passed.
            if (!consistent(accepted.map { AcousticKeyword.distance(clip(t), clip(it), cancelled) }))
                return Decision(Outcome.AMBIGUOUS)
            if (cancelled()) return Decision(Outcome.CANCELLED)
            pending = t
            return d
        } finally { if (pending !== t) t.close() }
    }

    internal fun consistent(distances: List<Double>) =
        distances.size == count && distances.all { it.isFinite() && it <= phrase.limit }

    @Synchronized fun finish(allow: Boolean, confirmed: Boolean = false): Boolean {
        if (allow && needsConfirmation && !confirmed) return false
        val t = pending ?: return false
        pending = null
        if (allow && !closed) accepted.add(t) else t.close()
        return allow && !closed
    }

    @Synchronized fun save(vault: VoiceVault, expected: String?) {
        check(!closed && count == 3)
        vault.save(VoiceProfile(UUID.randomUUID().toString(), phrase,
            System.currentTimeMillis(), accepted, mode), expected)
    }

    @Synchronized override fun close() {
        closed = true
        finish(false)
        accepted.forEach { it.close() }
        accepted.clear()
    }
}
