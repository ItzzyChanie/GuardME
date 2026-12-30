package com.example.guardme

/** Stable IDs travel across the storage boundary. Labels and aliases are display metadata. */
internal enum class Phrase(
    val id: String, val label: String, val language: String,
    val family: String = id, val negative: Boolean = false,
    val variants: List<String> = emptyList()
) {
    HELP("help", "Help", "en"),
    HELP_ME("help_me", "Help me", "en"),
    GUARD("guardme_help", "GuardME help", "en", variants = listOf("Guard me help")),
    TULONG("tulong", "Tulong", "fil"),
    CONTRACTED("tulungan_contracted", "Tulungan nyo'ko", "fil", "tulungan",
        variants = listOf("Tulungan niyo'ko", "Tulungan n'yo 'ko")),
    FULL("tulungan_full", "Tulungan nyo ako", "fil", "tulungan",
        variants = listOf("Tulungan niyo ako", "Tulungan n'yo ako", "Tulungan ninyo ako")),
    TULOG("tulog", "Tulog", "fil", negative = true),
    KULONG("kulong", "Kulong", "fil", negative = true),
    HELPFUL("helpful", "Helpful", "en", negative = true);

    val enrollmentEligible get() = !negative
    fun qualifiedFor(reviewed: Set<String>) = enrollmentEligible && id in reviewed
    val qualified get() = qualifiedFor(emptySet())
    val limit get() = AcousticKeyword.LIMIT
    val margin get() = AcousticKeyword.GAP

    companion object {
        private val byId = entries.associateBy { it.id }
        fun find(id: String) = byId[id]
    }
}

internal enum class Category { GENERAL, PERSONAL, NEGATIVE }
internal enum class Outcome {
    CANDIDATE, UNKNOWN, AMBIGUOUS, NEGATIVE, QUALITY, NO_REFERENCES,
    UNSUPPORTED, CANCELLED, ERROR, MISMATCH
}

internal data class Decision(
    val outcome: Outcome,
    val phrase: Phrase? = null,
    val category: Category? = null,
    val distance: Double? = null,
    val competing: Double? = null,
    val negative: Double? = null,
    val separation: Double? = null,
    val comparisons: Int = 0,
    val extractionNs: Long = 0,
    val comparisonNs: Long = 0,
    val elapsedNs: Long = 0
) {
    val phraseId get() = phrase?.id
    val family get() = phrase?.family

    fun asVerdict() = AcousticKeyword.Verdict(phrase?.label, distance, separation,
        when (outcome) {
            Outcome.CANDIDATE -> "Acoustic candidate"
            Outcome.AMBIGUOUS -> "Ambiguous"
            else -> "Rejected"
        }, outcome.name, this)
}
