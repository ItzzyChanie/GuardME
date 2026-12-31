package com.example.guardme

import kotlin.math.abs

internal class HardFallDetector(
    private val lowG: Double = 0.62,
    private val impactG: Double = 2.6,
    private val rotationRadians: Double = 0.65,
    private val stillMs: Long = 900
) {
    private val rotation = DoubleArray(3)
    private var gyroMs = -1L
    private var spin = 0.0

    fun gyro(timeMs: Long, axes: FloatArray) {
        val delta = timeMs - gyroMs
        if (gyroMs >= 0 && delta !in 1L..120L) reset()
        else if (lightSince >= 0 || impactWindowUntil >= timeMs || impactAt >= 0) {
            for (i in rotation.indices) rotation[i] += axes[i].toDouble() * delta / 1000
        }
        gyroMs = timeMs
        spin = kotlin.math.sqrt(axes.sumOf { it.toDouble() * it })
    }
    private var previousMs = -1L
    private var lightSince = -1L
    private var impactWindowUntil = -1L
    private var impactAt = -1L
    private var quietSince = -1L
    private var lastMagnitude = 1.0

    fun reset() {
        previousMs = -1L
        rotation.fill(0.0)
        lightSince = -1L
        impactWindowUntil = -1L
        impactAt = -1L
        quietSince = -1L
    }

    fun sample(timeMs: Long, gravity: Double): Boolean {
        if (timeMs <= previousMs || timeMs - previousMs > 120) reset()
        previousMs = timeMs
        if (gyroMs < 0 || abs(timeMs - gyroMs) > 120) {
            reset()
            return false
        }
        val change = abs(gravity - lastMagnitude)
        lastMagnitude = gravity

        if (impactAt >= 0) {
            if (timeMs - impactAt > 2400) {
                reset()
            } else {
                val turned = rotation.sumOf { it * it } >= rotationRadians * rotationRadians
                if (!turned || spin > 0.35 || gravity !in 0.8..1.2 || change > 0.14) quietSince = -1
                else if (quietSince < 0) quietSince = timeMs
                if (quietSince >= 0 && timeMs - quietSince >= stillMs) {
                    reset()
                    return true
                }
            }
            return false
        }

        if (gravity < lowG) {
            if (lightSince < 0) {
                rotation.fill(0.0)
                lightSince = timeMs
            }
            if (timeMs - lightSince >= 80) impactWindowUntil = timeMs + 550
        } else {
            lightSince = -1
            if (timeMs <= impactWindowUntil && gravity >= impactG) {
                impactAt = timeMs
                impactWindowUntil = -1
            }
        }
        return false
    }
}
