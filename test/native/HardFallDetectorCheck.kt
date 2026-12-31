package com.example.guardme

fun main() {
    val detector = HardFallDetector()
    var time = 0L
    fun feed(samples: Int, spin: Float = 0f, gravity: (Int) -> Double): Int =
        (0 until samples).count {
            time += 20
            detector.gyro(time, floatArrayOf(spin, 0f, 0f))
            detector.sample(time, gravity(it))
        }

    check(feed(100) { if (it % 2 == 0) 0.87 else 1.16 } == 0)
    check(feed(1) { 3.1 } == 0 && feed(80) { 1.0 } == 0)
    check(feed(7) { 0.3 } == 0 && feed(1) { 3.2 } == 0)
    check(feed(55) { 1.0 } == 0)
    check(feed(7, 7f) { 0.3 } == 0 && feed(1) { 3.2 } == 0)
    check(feed(55) { 1.0 } == 1 && feed(70) { 1.0 } == 0)

    check(feed(7, 7f) { 0.3 } == 0 && feed(1) { 3.2 } == 0)
    check(feed(140) { if (it % 2 == 0) 0.65 else 1.45 } == 0)
    check(feed(70) { 1.0 } == 0)

    check(feed(7) { 0.3 } == 0)
    time += 400
    check(feed(1) { 3.2 } == 0 && feed(70) { 1.0 } == 0)
    println("Hard fall checks passed")
}
