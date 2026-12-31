package com.example.guardme

import kotlin.math.abs
import kotlin.math.sqrt

// Derived from HardFallDetector. SensorSession owns continuity, ordering and units.
internal interface FallInput {
    fun reset()
    fun observeMotion(tNs: Long, receiptNs: Long, axes: FloatArray) {}
    fun gyro(time: Long, axes: FloatArray)
    fun sample(time: Long, gravity: Double): Boolean
}

internal class FallEpisode(private val sensitivity: String = "Medium") : FallInput {
    enum class Phase { IDLE, LOW, WAIT_HIGH, ARMED, OBSERVE, RECOVERY }
    enum class Outcome { NONE, RESET, INCOMPLETE, EXPIRED, SHAKE, AMBIGUOUS, POTENTIAL }

    private companion object {
        const val LOW_G = 0.62
        const val LOW_MS = 80L
        const val WINDOW_MS = 550L
        const val IMPACT_G = 2.6
        const val TURN_RAD = 0.65
        const val MAX_SPIN = 0.35
        const val MAX_CHANGE = 0.14
        const val QUIET_MS = 900L
        const val OBSERVE_MS = 2400L
    }

    var phase = Phase.IDLE
        private set
    var outcome = Outcome.NONE
        private set
    var shakeCount = 0
        private set
    private val shake = ShakeDetector()
    private var vetoThrough = -1L
    private val rotation = DoubleArray(3)
    private var gyroMs = -1L
    private var spin = 0.0
    private var start = -1L
    private var lowSamples = 0
    private var lastLow = -1L
    private var impact = -1L
    private var quiet = -1L
    private var previous = 1.0

    private fun finish(reason: Outcome) {
        outcome = reason
        phase = if (impact >= 0) Phase.RECOVERY else Phase.IDLE
        rotation.fill(0.0)
        start = -1
        lastLow = -1
        quiet = -1
    }

    override fun reset() {
        impact = -1
        finish(Outcome.RESET)
        shake.reset()
        vetoThrough = -1
        gyroMs = -1
        spin = 0.0
        previous = 1.0
    }

    // Private observer only. Never touch Motion's detector, listener or output.
    override fun observeMotion(tNs: Long, receiptNs: Long, axes: FloatArray) {
        if (shake.sample(tNs, receiptNs, axes[0].toDouble(), axes[1].toDouble(),
                axes[2].toDouble(), sensitivity)) {
            shakeCount++
            vetoThrough = tNs / 1_000_000
            finish(Outcome.SHAKE)
        }
    }

    override fun gyro(time: Long, axes: FloatArray) {
        // Clip the first integration interval to the actual low-g onset.
        if (phase == Phase.LOW || phase == Phase.ARMED || (phase == Phase.OBSERVE && !turnClosed)) {
            val delta = time - maxOf(gyroMs, start)
            for (i in rotation.indices) rotation[i] += axes[i].toDouble() * delta / 1000
        }
        gyroMs = time
        spin = sqrt(axes.sumOf { it.toDouble() * it })
    }

    override fun sample(time: Long, gravity: Double): Boolean {
        if (time <= vetoThrough) return false
        val change = abs(gravity - previous)
        previous = gravity

        if (impact >= 0) {
            if (time - impact > OBSERVE_MS) {
                impact = -1
                if (phase == Phase.OBSERVE) finish(Outcome.EXPIRED)
                phase = Phase.IDLE
            } else {
                if (phase == Phase.RECOVERY) return false
                // Consecutive high readings belong to the same contact.
                if (gravity >= IMPACT_G && !inContact) {
                    finish(Outcome.AMBIGUOUS)
                    return false
                }
                inContact = gravity >= IMPACT_G
                // Freeze turn at the first near-rest sample. Later handling
                // cannot supply missing rotation during an otherwise quiet tail.
                if (!turnClosed && spin <= MAX_SPIN && gravity in 0.8..1.2) {
                    turnClosed = true
                    if (rotation.sumOf { it * it } < TURN_RAD * TURN_RAD) {
                        finish(Outcome.INCOMPLETE)
                        return false
                    }
                }
                if (spin > MAX_SPIN || gravity !in 0.8..1.2 || change > MAX_CHANGE) quiet = -1
                else if (quiet < 0) quiet = time
                if (quiet >= 0 && time - quiet >= QUIET_MS) {
                    finish(Outcome.POTENTIAL)
                    return true
                }
                return false
            }
        }

        if (phase == Phase.ARMED && time - lastLow > WINDOW_MS) finish(Outcome.EXPIRED)
        if (phase == Phase.WAIT_HIGH) {
            if (gravity >= LOW_G) phase = Phase.IDLE
            return false
        }
        if (gravity < LOW_G) {
            if (phase != Phase.LOW) {
                if (phase == Phase.ARMED) finish(Outcome.INCOMPLETE)
                phase = Phase.LOW
                start = time
                lowSamples = 0
                rotation.fill(0.0)
            }
            if (time - start > WINDOW_MS) {
                finish(Outcome.INCOMPLETE)
                phase = Phase.WAIT_HIGH
                return false
            }
            if (lowSamples < 3) lowSamples++
            lastLow = time
            return false
        }
        if (phase == Phase.LOW) {
            if (lowSamples < 3 || lastLow - start !in LOW_MS..WINDOW_MS || time - lastLow > WINDOW_MS) {
                finish(Outcome.INCOMPLETE)
                return false
            }
            phase = Phase.ARMED
        }
        if (phase == Phase.ARMED && gravity >= IMPACT_G) {
            impact = time
            inContact = true
            turnClosed = false
            phase = Phase.OBSERVE
        }
        return false
    }

    private var inContact = false
    private var turnClosed = false
}
