package com.example.guardme

// GSM temporary status reports may be followed by a final report.
internal fun acceptReceipt(kind: String, old: Int?, next: Int?): Boolean {
    if (next == null || old == next) return false
    return when (kind) {
        "sent" -> old == null
        "delivery" -> old == null || (old !in 0..31 && old !in 64..127)
        else -> false
    }
}
