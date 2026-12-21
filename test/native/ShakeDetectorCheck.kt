package com.example.guardme

// Pure JVM boundary checks. No Android, device, or SMS interfaces.
fun main() {
    fun run(level: String, amplitude: Double, alternating: Boolean = true,
            lag: Long = 10_000_000L, pulseCount: Int = 5, gap: Boolean = false): Int {
        val detector = ShakeDetector()
        var count = 0
        for (i in 0..80) {
            val t = 1_000_000_000L + i * 20_000_000L + if (gap && i >= 35) 500_000_000L else 0L
            val pulse = (i - 20) / 7
            val x = if (i >= 20 && (i-20)%7 == 0 && pulse < pulseCount)
                if (alternating && pulse % 2 == 1) -amplitude else amplitude
                else 0.0
            if (detector.sample(t, t+lag, x, 0.0, 9.81, level)) {
                check(detector.durationMs == 560L)
                count++
            }
        }
        return count
    }
    check(run("Medium", 0.0) == 0)
    check(run("Medium", 25.0, pulseCount = 1) == 0)
    check(run("Medium", 25.0, alternating = false) == 0)
    check(run("Medium", 25.0, lag = 500_000_000L) == 0)
    check(run("Medium", 25.0, gap = true) == 0)
    check(run("Medium", 25.0, pulseCount = 4) == 0)
    check(run("High", 14.0) == 1)
    check(run("Medium", 14.0) == 0)
    check(run("Medium", 19.0) == 1)
    check(run("Low", 19.0) == 0)
    check(run("Low", 25.0) == 1)
    println("11 shake detector boundary checks passed")
}
