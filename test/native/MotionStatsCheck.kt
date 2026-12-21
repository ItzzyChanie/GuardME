package com.example.guardme

import java.io.PrintWriter
import java.io.StringWriter

fun main() {
    val stats = MotionStats()
    fun summary(): String {
        val out = StringWriter()
        stats.dump(PrintWriter(out), 9_000_000_000, 5000, summaryOnly = true)
        return out.toString()
    }
    stats.begin(1_000_000_000, 1000)
    stats.screenOff(1_010_000_000, 1010, true)
    stats.sample(1_015_000_000, 1_020_000_000, 1020, 9.8)
    // Hardware samples are 20 ms apart but CPU suspension delayed delivery.
    stats.sample(1_035_000_000, 3_040_000_000, 1040, 9.8, true)
    stats.screenOn(3_050_000_000, 1050, true)
    val row = summary().lineSequence().first { it.startsWith("standby ") }
    for (field in listOf("sleepMs=2000", "callbacks=2", "maxSampleGapNs=20000000",
            "maxDeliveryNs=2005000000", "maxInternalPauseNs=2020000000",
            "maxSuspendMs=2000", "stale150ms=1", "gaps=0", "stalls=1",
            "stallsWhileHeld=1", "maxEdgeSilenceNs=10000000")) {
        check(field in row.split(' ')) { field }
    }
    // No callbacks until screen-on must never be counted as continuous monitoring.
    stats.screenOff(4_000_000_000, 2000, false)
    stats.screenOn(6_000_000_000, 4000, false)
    stats.sample(4_020_000_000, 6_020_000_000, 4020, 9.8)
    val silent = summary().lineSequence().last { it.startsWith("standby ") }
    check("callbacks=0" in silent && "maxEdgeSilenceNs=2000000000" in silent)
    check("sleepMs=0" in silent && "stale150ms=0" in silent)
    check("windowNs=" !in summary())
    stats.begin(7_000_000_000, 4150)
    stats.screenOff(7_000_000_000, 4150, true)
    stats.sample(7_010_000_000, 7_020_000_000, 4170, 9.8)
    stats.sample(7_310_000_000, 7_320_000_000, 4470, 9.8, false)
    stats.screenOn(7_330_000_000, 4480, false)
    val gap = summary().lineSequence().last { it.startsWith("standby ") }
    check("gaps=1" in gap && "maxSuspendMs=0" in gap && "stallsWhileHeld=0" in gap)
    println("Standby timing checks passed")
}
