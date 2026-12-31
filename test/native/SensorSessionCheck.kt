package com.example.guardme

import com.example.guardme.Stream.*
import java.lang.management.ManagementFactory
import kotlin.math.abs

private const val M = 1_000_000L
private val rest = floatArrayOf(0f, 0f, 9.80665f)
private val zero = FloatArray(3)

private class Fake : SensorPort {
    var missing = false
    var fail: Stream? = null
    var denied = false
    var calls = 0
    var releases = 0
    val listeners = mutableSetOf<Stream>()
    lateinit var sink: SensorSession
    override fun maximumRange(stream: Stream) = if (missing && stream == GYRO) null else 80f
    override fun register(session: SensorSession, stream: Stream, periodUs: Int, latencyUs: Int): Boolean {
        check(periodUs == 20000 && latencyUs == 0)
        calls++
        sink = session
        if (denied && stream == GYRO) throw SecurityException()
        return stream != fail && listeners.add(stream)
    }
    override fun unregister(session: SensorSession) {
        check(session === sink && !session.active)
        listeners.clear()
        releases++
    }
}

private class Rig {
    val port = Fake()
    val owner = Qualification(port)
    val s get() = port.sink
    var t = 1000L
    fun start() = check(owner.start(t*M))
    fun send(stream: Stream, v: FloatArray, at: Long = t, now: Long = t) =
        s.accept(stream, at*M, now*M, v)
    fun pair(g: Float = 1f, spin: Float = 0f) {
        send(GYRO, floatArrayOf(0f, spin, 0f))
        send(ACCEL, floatArrayOf(g*9.80665f, 0f, 0f))
        t += 20
    }
    fun hit() {
        repeat(7) { pair(.3f, 7f) }
        pair(3.2f)
    }
    fun settle() = repeat(70) { pair() }
}

fun main() {
    fun test(name: String, run: Rig.() -> Unit) {
        Rig().run()
        println("PASS $name")
    }
    test("stationary") {
        start(); settle()
        check(s.pairs == 70L && abs(s.lastG-1) < 1e-6 && s.candidates == 0L)
    }
    test("ordinary irregular intervals") {
        start()
        repeat(90) { pair(.9f + (it%3)*.1f); t += it%5 - 2 }
        check(s.breaks == 0L && s.pairs == 90L && s.candidates == 0L)
    }
    test("three axes and copied data") {
        start()
        val v = floatArrayOf(2f,-3f,6f)
        send(GYRO,v); v.fill(0f)
        send(ACCEL,floatArrayOf(-2f,3f,6f))
        check(s.spin == 7.0 && abs(s.lastG - 7/9.80665) < 1e-9)
    }
    test("low g and impact units") {
        start(); pair(.3f); check(abs(s.lastG-.3)<1e-6)
        pair(3.2f); check(abs(s.lastG-3.2)<1e-6)
    }
    test("reference turn impact quiet") {
        start(); hit(); settle(); settle(); check(s.candidates == 1L)
    }
    test("asynchronous causal pairing") {
        start(); send(GYRO,floatArrayOf(1f,0f,0f))
        t += 20; send(GYRO,floatArrayOf(5f,0f,0f)); send(ACCEL,rest,t-10)
        check(s.spin == 1.0 && s.pairs == 1L)
        send(ACCEL,rest); check(s.spin == 5.0 && s.pairs == 2L)
    }
    test("different rates and reversed delivery") {
        start()
        repeat(61) {
            send(ACCEL,rest)
            if (it%2 == 0) send(GYRO,zero)
            t += 20
        }
        check(s.pairs == 61L && s.breaks == 0L)
    }
    for (kind in Stream.entries) {
        test("missing $kind bounded backlog") {
            start()
            repeat(18) { if (kind == GYRO) send(ACCEL,rest) else send(GYRO,zero); t += 20 }
            check(s.pairs == 0L && s.breaks == 2L)
        }
        test("late $kind invalidates impact") {
            start(); hit(); t += 201
            send(kind,zero,t-201); check(s.breaks == 1L)
            settle(); check(s.candidates == 0L)
        }
        test("duplicate and reversed $kind") {
            start(); pair()
            send(kind,zero,t-20); send(kind,zero,t-21)
            pair(); check(s.pairs == 2L && s.breaks == 0L)
        }
        test("invalid $kind") {
            start()
            for (value in listOf(FloatArray(2),floatArrayOf(0f,Float.NaN,0f),
                floatArrayOf(Float.POSITIVE_INFINITY,0f,0f),floatArrayOf(0f,0f,-81f))) {
                send(kind,value)
            }
            check(s.breaks == 4L && s.pairs == 0L)
        }
        test("registration failure $kind") {
            port.fail = kind
            check(!owner.start(t*M) && port.listeners.isEmpty() && port.releases == 1)
            port.fail = null; start(); check(port.listeners.size == 2)
        }
    }
    test("missing hardware and denied registration") {
        port.missing = true; check(!owner.start(t*M) && port.calls == 0)
        port.missing = false; port.denied = true
        check(!owner.start(t*M) && port.listeners.isEmpty())
    }
    test("future timestamp") {
        start(); send(GYRO,zero,t+1); check(s.breaks == 1L)
    }
    test("receipt age inclusive and buffered expiry") {
        start(); send(GYRO,zero,t,t+200); send(ACCEL,rest,t,t+200)
        check(s.pairs == 1L)
        t += 20; send(GYRO,zero,t,t+199); send(ACCEL,rest,t+2,t+201)
        check(s.breaks == 1L && s.pairs == 1L)
    }
    test("gap boundary and interruption") {
        start(); pair(); t += 100; pair(); check(s.breaks == 0L)
        hit(); t += 101; settle()
        check(s.breaks == 1L && s.candidates == 0L)
    }
    test("repeated start stop and late callback") {
        repeat(5) { start() }; check(port.calls == 2)
        pair(); repeat(5) { owner.stop() }
        pair(); check(s.pairs == 1L && port.releases == 1 && port.listeners.isEmpty())
    }
    test("restart during quiet") {
        start(); hit(); val old = s
        owner.stop(); start()
        old.accept(GYRO,t*M,t*M,zero); send(GYRO,zero,t-1); send(ACCEL,rest)
        check(s.pairs == 0L && !old.active)
        t += 20; settle(); check(s.candidates == 0L)
        hit(); settle(); check(s.candidates == 1L)
    }
    test("shake fanout survives stop and restart") {
        val shake = ShakeDetector()
        var hits = 0
        start()
        for (i in 0..80) {
            if (i == 28) owner.stop()
            if (i == 36) start()
            val x = if (i in 20..48 && (i-20)%7 == 0) {
                if ((i-20)/7%2 == 0) 25f else -25f
            } else 0f
            val a = floatArrayOf(x,0f,9.81f)
            send(GYRO,zero); send(ACCEL,a)
            if (shake.sample(t*M,t*M,a[0].toDouble(),0.0,a[2].toDouble(),"Medium")) hits++
            t += 20
        }
        check(hits == 1 && shake.durationMs == 560L && s.candidates == 0L)
    }
    test("asynchronous complete candidate with jitter") {
        start()
        for (i in 0..80) {
            val light = i < 7
            val g = if (light) .3f else if (i == 7) 3.2f else 1f
            send(GYRO, floatArrayOf(0f,0f,if (light) 7f else 0f))
            send(ACCEL, floatArrayOf(0f,0f,g*9.80665f), t+4, t+6)
            t += 19 + i%3
        }
        check(s.pairs == 80L && s.breaks == 0L && s.candidates == 1L)
    }
    test("gyro expired while buffered with fresh acceleration") {
        start()
        send(GYRO,zero)
        send(ACCEL,rest,t+20,t+201)
        check(s.breaks == 1L && s.pairs == 0L)
        t += 220; pair(); check(s.pairs == 1L)
    }
    test("sensor loss invalidates queued samples before re-registration") {
        start(); hit(); send(GYRO,zero)
        val previous = s
        owner.stop(); port.missing = true
        check(!owner.start(t*M))
        port.missing = false; start()
        previous.accept(ACCEL,t*M,t*M,rest)
        settle()
        check(previous.pairs == 8L && s.pairs == 70L && s.candidates == 0L)
    }
    benchmark()
}

private fun benchmark() {
    val rig = Rig()
    val begin = System.nanoTime()
    rig.start()
    val init = System.nanoTime()-begin
    val session = rig.s
    var time = 1000*M
    fun feed(i: Int) {
        if (i%2 == 0) {
            time += 20*M
            session.accept(GYRO,time,time,zero)
        } else session.accept(ACCEL,time,time,rest)
    }
    repeat(20000) { feed(it) }
    val bean = ManagementFactory.getThreadMXBean() as com.sun.management.ThreadMXBean
    val n = 200000
    var sum = 0L
    var max = 0L
    val cpu = bean.currentThreadCpuTime
    val bytes = bean.currentThreadAllocatedBytes
    repeat(n) {
        val start = System.nanoTime()
        feed(it)
        val elapsed = System.nanoTime()-start
        sum += elapsed
        max = maxOf(max,elapsed)
    }
    val allocated = bean.currentThreadAllocatedBytes-bytes
    val used = bean.currentThreadCpuTime-cpu
    check(session.pairs == 110000L && session.breaks == 0L)
    println("JVM fakeInitNs=$init events=$n meanNs=${sum.toDouble()/n} maxNs=$max cpuNs=$used allocatedBytes=$allocated")
}
