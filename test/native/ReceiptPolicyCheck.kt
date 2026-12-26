package com.example.guardme

fun main() {
    check(fitsEmergencySms(1, "7-bit", 155))
    check(!fitsEmergencySms(1, "7-bit", 156))
    check(!fitsEmergencySms(1, "16-bit", 50))
    check(!fitsEmergencySms(2, "7-bit", 150))
    check(!fitsEmergencySms(1, "7-bit", 0))
    check(acceptReceipt("sent", null, -1))
    check(!acceptReceipt("sent", -1, 1))
    check(!acceptReceipt("delivery", null, null))
    check(acceptReceipt("delivery", 32, 0))
    check(!acceptReceipt("delivery", 0, 0))
    check(!acceptReceipt("delivery", 0, 65))
    check(!acceptReceipt("delivery", 65, 0))
    check(acceptReceipt("sent", null, 16))
    check(!acceptReceipt("sent", 16, -1))
    // Exercise the same one-segment routing helper as EmergencySms, with
    // inert callbacks in place of Android SMS operations.
    for (method in listOf("manual", "shake", "tile", "widget")) {
        val widget = method == "widget"
        val tile = method == "tile"
        check(WidgetRequest.matchesHost(widget, widget || tile, widget, tile, method == "shake"))
        var submissions = 0
        routeSms(1, listOf("sent"), listOf("delivery"),
            { submissions++ }, { error("unexpected multipart handoff") })
        check(submissions == 1)
    }
    println("SMS receipt and single-segment routing checks passed")
}
