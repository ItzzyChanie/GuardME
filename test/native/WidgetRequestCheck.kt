package com.example.guardme

fun main() {
    val ids = intArrayOf(7, 18)
    fun tap(id: Int, action: String? = WidgetRequest.ACTION, restored: Boolean = false,
            locked: Boolean = false, interactive: Boolean = true) =
        WidgetRequest.accepts(action, id, ids, restored, locked, interactive)

    // Cold start depends only on the current host binding, never an in-memory token.
    check(tap(7) && tap(18))
    check(!tap(0) && !tap(6) && !tap(7, null) && !tap(7, "other"))
    check(!tap(7, restored = true) && !tap(7, locked = true) && !tap(7, interactive = false))
    check(WidgetRequest.matchesHost(true, true, true, false, false))
    check(!WidgetRequest.matchesHost(false, false, true, false, false))
    check(!WidgetRequest.matchesHost(false, true, true, false, false))
    check(!WidgetRequest.matchesHost(true, true, false, true, false))
    check(!WidgetRequest.matchesHost(true, true, true, true, false))
    check(!WidgetRequest.matchesHost(true, true, true, false, true))
    val gate = SosGate()
    check(gate.rejection(false, false, 30000)!!.contains("30 seconds"))
    check(gate.rejection(false, false, 1) != null)
    check(gate.rejection(false, false, 0) == null)
    check(gate.rejection(true, false, 0) != null)
    check(gate.rejection(false, true, 0) != null)
    check(gate.reserve(Any()) && gate.rejection(false, false, 0) != null)
    println("Widget launch, host binding and guard checks passed")
}
