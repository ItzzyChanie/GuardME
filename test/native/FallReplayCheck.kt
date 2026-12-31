package com.example.guardme

import com.example.guardme.Stream.*
import java.lang.management.ManagementFactory
import kotlin.math.sin

private const val NS = 1_000_000L

// Generate each trace once. Replay the same axes, timestamps and interruptions.
private class Frame(val t: Long, val a: FloatArray, val w: FloatArray,
                    val fault: String, val impact: Boolean)
private class Trace {
    val frames = mutableListOf<Frame>()
    var time = 1000L
    fun step(g: Double = 1.0, spin: Double = 0.0, dt: Int = 20, x: Double = 0.0,
             fault: String = "", hit: Boolean = false) {
        time += dt
        frames += Frame(time, floatArrayOf(x.toFloat(),0f,(g*9.80665).toFloat()),
            floatArrayOf(0f,spin.toFloat(),0f), fault, hit)
    }
    fun rest(n: Int = 65) = repeat(n) { step() }
    fun low(n: Int = 7, spin: Double = 7.0, g: Double = .3) =
        repeat(n) { step(g,spin) }
    fun hit(g: Double = 3.2) = step(g,hit=true)
    fun fall() { low(); hit() }
    fun gait(amplitude: Double, turn: Double, period: Double) =
        repeat(140) { step(1+amplitude*sin(it*period),turn*sin(it*period+.4)) }
    fun shake(force: Double = 21.0) {
        repeat(29) { step(x=if (it%7 != 0) 0.0 else if (it%14 == 0) force else -force) }
    }
}

private class Original : FallInput {
    private var reference = HardFallDetector()
    override fun reset() { reference = HardFallDetector() }
    override fun gyro(time: Long, axes: FloatArray) = reference.gyro(time,axes)
    override fun sample(time: Long, gravity: Double) = reference.sample(time,gravity)
}

private class Trial(val revised: Boolean, val level: String) {
    val episode = if (revised) FallEpisode(level) else null
    private val motion = ShakeDetector()
    private fun fresh(t: Long) = SensorSession(t, floatArrayOf(78.4532f,80f),episode ?: Original()).apply { active=true }
    var session = fresh(0)
    var alerts = 0
    var shakes = 0
    var firstImpact = -1L
    var latency = -1L
    fun play(trace: Trace) {
        for (f in trace.frames) {
            val t = f.t*NS
            if (f.impact && firstImpact < 0) firstImpact = f.t
            if (f.fault == "restart" || f.fault == "cancel") {
                val old = session
                old.active=false
                if (f.fault == "restart") session=fresh(t)
                old.accept(GYRO,t,t,f.w)
                old.accept(ACCEL,t,t,f.a)
                continue
            }
            val a = f.a
            if (motion.sample(t,t,a[0].toDouble(),0.0,a[2].toDouble(),level)) shakes++
            val before = session.candidates
            if (f.fault == "reverse") session.accept(ACCEL,t-40*NS,t,a)
            if (f.fault != "no gyro") {
                session.accept(GYRO,t,if (f.fault=="late gyro") t+201*NS else t,f.w)
                if (f.fault=="duplicate") session.accept(GYRO,t,t,f.w)
            }
            if (f.fault != "no accel") session.accept(ACCEL,t,if (f.fault=="late accel") t+201*NS else t,a)
            if (session.candidates > before) {
                alerts++
                if (latency < 0 && firstImpact >= 0) latency = f.t-firstImpact
            }
        }
    }
}

fun main() {
    fun compare(group: String, name: String, expected: Int, level: String = "Medium",
                motion: Int? = null, build: Trace.() -> Unit) {
        val trace = Trace().apply { rest(25); build(); rest(130) }
        val a = Trial(false,level)
        val b = Trial(true,level)
        a.play(trace); b.play(trace)
        val result = b.episode!!
        val match = if (expected < 0) "open" else if (expected == b.alerts) "yes" else "miss"
        println("ROW|$group|$name|$expected|${a.alerts}|${b.alerts}|$match|${result.outcome}|${a.latency}|${b.latency}|${b.shakes}|")
        check(a.shakes == b.shakes)
        if (motion != null) check(b.shakes == motion && result.shakeCount == motion)
        // Exploratory positives explicitly record misses. Regression assertions
        // concern deterministic boundaries and preservation, not human labels.
        if (group == "control" || group == "ordinary" || group == "validation") check(b.alerts == expected) { name }
        if (group == "supported") check(a.alerts == expected && b.alerts == expected) { name }
    }

    compare("supported","reference turn then quiet",1) { fall() }
    compare("supported","broad impact",1) { low(); hit(); step(3.6); step(2.9) }
    compare("supported","limited movement",1) {
        fall(); repeat(60) { step(1+.045*sin(it.toDouble()),.22) }
    }
    compare("supported","reposition then settle",1) {
        fall(); repeat(55) { step(1.1,.55) }
    }
    compare("supported","after walking",1) { gait(.2,.6,.23); low(9,5.5); hit(2.85) }
    compare("supported","jittered 16 to 23 ms",1) {
        repeat(9) { step(.48,6.4,16+it%8) }; hit(3.6)
    }
    compare("supported","small net turn above gate",1) { low(7,5.5); hit() }
    compare("supported","near range high peak",1) { low(); hit(7.9) }
    compare("probe","no low g with turn",1) { low(8,7.0,.82); hit() }
    compare("probe","impact then rest only",1) { hit() }
    compare("probe","small turn",1) { low(7,2.0); hit() }
    compare("probe","no turn",1) { low(7,0.0); hit() }
    compare("probe","turn only after contact",1) { low(7,0.0); hit(); repeat(7) { step(1.0,6.0) } }
    compare("probe","continued movement",1) { fall(); gait(.27,.65,.4) }
    compare("probe","two separate events inside observation",2) { fall(); rest(52); fall() }
    compare("probe","two low readings 100 ms apart",1) { step(.3); step(.3,8.0,100); hit() }

    compare("ordinary","stationary",0) { rest(120) }
    compare("ordinary","walking",0) { gait(.15,.4,.25) }
    compare("ordinary","walking held",0) { gait(.28,1.4,.22) }
    compare("ordinary","walking pocket",0) { gait(.48,1.7,.28) }
    compare("ordinary","running",0) { gait(.87,2.9,.44) }
    compare("ordinary","sit",0) { low(6,1.0,.72); step(1.5) }
    compare("ordinary","sit fast",0) { low(6,1.3); hit(2.8) }
    compare("ordinary","stand",0) { step(1.45); step(.8) }
    compare("ordinary","phone rotation",0) { repeat(35) { step(1.0,2.3) } }
    compare("ordinary","table placement",0) { low(8,7.0,.82); hit() }
    compare("ordinary","pickup",0) { step(1.65); low(3,4.0,.77) }
    compare("ordinary","pocket adjustment",0) { gait(.38,3.2,.13); step(2.3) }
    compare("ordinary","vehicle jolt",0) { step(x=26.0); step(x=-13.0) }
    compare("ordinary","minor bump",0) { low(); hit(2.25) }
    compare("ordinary","isolated spike",0) { hit(6.0) }
    compare("ordinary","repeated shake",0,motion=2) { shake(); rest(24); shake() }
    for (level in listOf("Low","Medium","High")) {
        compare("ordinary","shake crossing fall $level",0,level,1) {
            fall(); rest(18); shake(if (level=="Low") 25.0 else 19.0)
        }
    }

    compare("open","early off-axis peaks after impact",-1,"Low") { fall(); rest(5); shake(25.0) }
    compare("open","rotating phone drop", -1) { fall() }
    compare("open","drop then bounce",-1) { fall(); rest(4); hit(2.8) }
    compare("open","straight drop",-1) { low(16,0.0); hit(5.1) }
    compare("open","short shake below five peaks",-1) {
        fall(); repeat(22) { step(x=if(it%7==0) (if(it%14==0) 20.0 else -20.0) else 0.0) }
    }
    compare("open","continued rotation reverses turn",-1) { fall(); repeat(7) { step(1.0,-6.0) } }

    compare("control","overlap short low inherits deadline",0) {
        low(); rest(3); low(3,18.0); hit()
    }
    compare("control","long low beyond 550 ms",0) { low(32); hit() }
    compare("control","expired impact",0) { low(); rest(28); hit() }
    compare("control","late unrelated rotation",0) {
        low(7,0.0); hit(); rest(35); repeat(8) { step(1.0,5.0) }
    }
    compare("control","rotation before onset",0) { repeat(15) { step(1.0,5.0) }; low(7,0.0); hit() }
    compare("control","opposite turns cancel",0) {
        step(.3); low(4,10.0); low(4,-10.0); hit()
    }
    compare("control","two separated hits",0) { fall(); rest(10); hit() }
    compare("control","duplicate within same episode",1) { fall(); rest(52); fall() }
    compare("control","independent after recovery",2) { fall(); rest(125); fall() }
    compare("control","retry after expiry",1) { low(); rest(32); fall() }
    compare("control","retry after shake",1) { shake(); rest(35); fall() }
    compare("control","retry after ambiguity",1) { fall(); rest(6); hit(); rest(125); fall() }
    compare("control","quiet timeout then retry",1) { fall(); gait(.35,1.2,.5); fall() }
    compare("control","incomplete",0) { low() }
    compare("control","missing gyro",0) { repeat(12) { step(.3,7.0,fault="no gyro") }; hit() }
    compare("control","missing accel",0) { fall(); repeat(12) { step(fault="no accel") } }
    for (fault in listOf("restart","cancel","late gyro","late accel")) {
        compare("control",fault,0) { fall(); step(fault=fault) }
    }
    compare("control","invalid acceleration",0) { fall(); step(Double.NaN) }
    compare("control","out of range",0) { low(); hit(9.0) }
    compare("control","gap 121 ms",0) { low(); step(3.2,dt=121) }
    compare("control","duplicate and reversed timestamps",1) {
        fall(); step(fault="duplicate"); step(fault="reverse")
    }
    for (delay in listOf(550,551)) compare("control","impact delay $delay",if(delay==550) 1 else 0) {
        low(); rest(25); step(3.2,dt=delay-500,hit=true)
    }
    for (duration in listOf(79,80)) compare("control","low duration $duration",if(duration==80) 1 else 0) {
        low(4,10.0); step(.3,10.0,duration-60); hit()
    }
    for (delay in listOf(1500,1520)) compare("control","quiet begins $delay",if(delay==1500) 1 else 0) {
        fall(); repeat(delay/20-1) { step(1.0,.6) }
    }
    // Additional validation traces, separate from the development matrix.
    compare("validation","early turn at 17 ms cadence",1) {
        low(8,0.0); hit(2.92); repeat(9) { step(1.08,5.2,17) }
    }
    compare("validation","late adjustment after settling",0) {
        low(9,0.0); hit(3.5); rest(14); repeat(9) { step(1.07,5.2,17) }
    }
    compare("validation","mixed cadence short second low",0) {
        low(9,4.7); rest(7); repeat(4) { step(.45,15.0,17) }; hit(3.8)
    }
    compare("validation","light walking and placement",0) {
        gait(.26,1.1,.31); step(.74,1.7); hit(2.7)
    }
    compare("validation","unequal gyro and acceleration cadence",1) {
        repeat(11) { step(.4,6.5,18,fault=if(it%2==1) "no gyro" else "") }; hit(3.05)
    }
    for (revised in listOf(false,true)) measure(revised)
}

private fun measure(revised: Boolean) {
    val trace = Trace().apply { rest(25); fall(); rest(130) }
    val s = SensorSession(0,floatArrayOf(78.4532f,80f),if(revised) FallEpisode() else Original())
    s.active=true
    val n = trace.frames.size*2*500
    val times = LongArray(n)
    var t = 0L
    fun loop(record: Boolean) {
        var i = 0
        repeat(if (record) 500 else 100) {
            for (f in trace.frames) {
                t += 20*NS
                val a = System.nanoTime()
                s.accept(GYRO,t,t,f.w)
                val b = System.nanoTime()
                s.accept(ACCEL,t,t,f.a)
                val c = System.nanoTime()
                if (record) {
                    times[i++] = b-a
                    times[i++] = c-b
                }
            }
        }
    }
    loop(false)
    val bean = ManagementFactory.getThreadMXBean() as com.sun.management.ThreadMXBean
    val cpu = bean.currentThreadCpuTime
    val alloc = bean.currentThreadAllocatedBytes
    loop(true)
    val bytes = bean.currentThreadAllocatedBytes-alloc
    val used = bean.currentThreadCpuTime-cpu
    times.sort()
    println("PERF revised=$revised n=$n mean=${times.average()} median=${(times[n/2-1]+times[n/2])/2.0} max=${times.last()} cpu=$used bytes=$bytes pairs=${s.pairs} breaks=${s.breaks} candidates=${s.candidates}")
    check(s.candidates == 600L && s.breaks == 0L && s.pairs == 600L*trace.frames.size)
}
