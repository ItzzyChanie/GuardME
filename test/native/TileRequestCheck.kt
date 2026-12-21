package com.example.guardme

import com.example.guardme.TileRequest.Route

fun main() {
    val tap = TileRequest()
    check(tap.begin("first", true, true, 0) == Route.DIRECT)
    check(tap.begin("duplicate", true, true, 1) == null)
    check(tap.consume("first", true, true, true, 20))
    check(!tap.consume("first", true, true, true, 21))
    check(tap.begin("revoked", true, true, 22) == Route.DIRECT)
    check(!tap.consume("revoked", true, true, false, 23))
    check(tap.begin("pin", true, false, 100) == Route.UNLOCK)
    check(!tap.consume("pin", false, false, false, 200))
    check(tap.unlocked("pin", 15100))
    check(!tap.cancel("pin", Route.UNLOCK))
    check(tap.consume("pin", false, false, false, 15200))
    check(!tap.unlocked("pin", 15201))
    check(tap.begin("blocked", true, true, 20000) == Route.DIRECT)
    check(tap.requireUnlock("blocked", 20001))
    check(!tap.cancel("blocked", Route.DIRECT))
    check(!tap.unlocked("blocked", 50001))
    check(tap.begin("cancelled", true, false, 51000) == Route.UNLOCK)
    check(tap.begin("new", false, false, 52000) == Route.NORMAL)
    check(!tap.unlocked("cancelled", 52001))
    check(!tap.consume("new", false, true, false, 52002))
    check(tap.begin("stale", false, true, 53000) == Route.NORMAL)
    check(!tap.consume("stale", false, false, true, 63000))
    println("Tile launch and authentication checks passed")
}
