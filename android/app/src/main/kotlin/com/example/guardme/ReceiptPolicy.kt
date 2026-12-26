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

internal fun <T> routeSms(count: Int, sent: List<T>, delivery: List<T>,
                          single: () -> Unit, multi: () -> Unit) {
    require(count > 0 && sent.size == count && delivery.size == count)
    if (count == 1) single() else multi()
}

internal fun fitsEmergencySms(parts: Int, encoding: String, units: Int) =
    parts == 1 && encoding == "7-bit" && units in 1..155
