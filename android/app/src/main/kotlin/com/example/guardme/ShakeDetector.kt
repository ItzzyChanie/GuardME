package com.example.guardme

import kotlin.math.sqrt

// High-pass acceleration, then require alternating peaks along a common axis.
// All times use elapsed realtime. Never trigger on stale FIFO playback.
internal class ShakeDetector {
    private var last = 0L
    private var first = 0L
    private var peak = 0L
    private var ready = 0L
    private var gx = 0.0
    private var gy = 0.0
    private var gz = 0.0
    private var ax = 0.0
    private var ay = 0.0
    private var az = 0.0
    var peaks = 0
        private set
    var durationMs = 0L
        private set

    fun reset() {
        last = 0
        peaks = 0
    }

    fun sample(t: Long, receipt: Long, x: Double, y: Double, z: Double, sensitivity: String): Boolean {
        val dt = t - last
        if (receipt - t !in 0L..150_000_000L || t <= last) {
            reset()
            return false
        }
        if (last == 0L || dt > 100_000_000L) {
            gx = x
            gy = y
            gz = z
            last = t
            ready = t + 300_000_000L
            peaks = 0
            return false
        }
        last = t
        val alpha = dt / (300_000_000.0 + dt)
        gx += alpha * (x - gx)
        gy += alpha * (y - gy)
        gz += alpha * (z - gz)
        if (t < ready) return false
        val dx = x - gx
        val dy = y - gy
        val dz = z - gz
        val strength = sqrt(dx*dx + dy*dy + dz*dz)
        val minimum = when (sensitivity) {
            "Low" -> 22.0
            "High" -> 12.0
            else -> 16.0
        }
        if (strength < minimum) return false
        if (t - peak > 350_000_000L || t - first > 1_150_000_000L) peaks = 0
        if (peaks == 0) {
            first = t
            ax = dx / strength
            ay = dy / strength
            az = dz / strength
        } else {
            val direction = if (peaks % 2 == 1) -1 else 1
            if (t - peak < 65_000_000L || direction * (dx*ax + dy*ay + dz*az) < 0.55*strength)
                return false
        }
        peak = t
        peaks++
        if (peaks < 5) return false
        durationMs = (t-first)/1_000_000
        reset()
        return true
    }
}
