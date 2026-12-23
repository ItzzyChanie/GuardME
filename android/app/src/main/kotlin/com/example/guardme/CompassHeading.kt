package com.example.guardme

import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.hypot

/** World east/north components of the screen's top direction, before declination. */
internal fun displayAzimuth(matrix: FloatArray, quarterTurns: Int): Double? {
    val column = if (quarterTurns % 2 == 0) 1 else 0
    val sign = if (quarterTurns == 1 || quarterTurns == 2) -1.0 else 1.0
    val east = sign * matrix[column]
    val north = sign * matrix[3 + column]
    // The horizontal projection becomes unstable with the screen near vertical.
    if (!east.isFinite() || !north.isFinite() || hypot(east, north) < 0.4) return null
    return (Math.toDegrees(atan2(east, north)) + 360.0) % 360.0
}

internal class CompassHeading {
    private var last: Double? = null
    private var pending: Double? = null
    private var at = 0L

    private fun gap(a: Double, b: Double) = abs((a - b + 540.0) % 360.0 - 180.0)

    fun reset() {
        last = null
        pending = null
        at = 0L
    }

    // A single anomalous quarter-turn should not spin the arrow or the camera.
    // Never resolve conflicting north estimates by guessing a fixed offset.
    fun accept(angle: Double?, check: Double?, now: Long): Double? {
        if (angle == null || !angle.isFinite() ||
            (check != null && gap(angle, check) > 45.0)) {
            reset()
            return null
        }
        val old = last
        val candidate = pending
        if (old != null && now - at < 600 && gap(angle, old) > 55.0 &&
            (candidate == null || gap(angle, candidate) > 30.0)) {
            pending = angle
            return old
        }
        pending = null
        last = angle
        at = now
        return angle
    }
}
