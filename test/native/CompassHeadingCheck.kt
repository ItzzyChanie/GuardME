package com.example.guardme

import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.sin

fun main() {
    for (degrees in 0 until 360 step 45) {
        val radians = Math.toRadians(degrees.toDouble())
        val c = cos(radians).toFloat()
        val s = sin(radians).toFloat()
        val flat = floatArrayOf(c, s, 0f, -s, c, 0f, 0f, 0f, 1f)
        for (turns in 0..3) {
            val angle = checkNotNull(displayAzimuth(flat, turns))
            val expected = (degrees - 90 * turns + 360) % 360
            check(abs((angle - expected + 540) % 360 - 180) < 0.01)
        }
    }
    check(displayAzimuth(floatArrayOf(1f,0f,0f, 0f,0.2f,0.98f, 0f,-0.98f,0.2f), 0) == null)
    val filter = CompassHeading()
    check(filter.accept(359.0, 1.0, 100) == 359.0)
    check(filter.accept(1.0, 359.0, 200) == 1.0)
    check(filter.accept(270.0, null, 300) == 1.0)
    check(filter.accept(1.0, null, 400) == 1.0)
    check(filter.accept(270.0, 0.0, 500) == null)
    check(filter.accept(0.0, 1.0, 600) == 0.0)
    check(filter.accept(90.0, 90.0, 700) == 0.0)
    check(filter.accept(92.0, 90.0, 800) == 92.0)
    check(filter.accept(null, null, 900) == null)
    check(filter.accept(270.0, null, 1000) == 270.0)
    check(filter.accept(0.0, null, 2000) == 0.0)
    println("Compass projection, tilt, wrap, disagreement, spike and turn checks passed")
}
