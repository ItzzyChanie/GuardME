package com.example.guardme

fun main() {
    val gate = SosGate()
    val ticket = ImpactTicket(gate)
    val session = SensorSession(0, floatArrayOf(78.4532f, 40f))
    session.active = true
    var receipt = 0L
    var candidate: Long? = null
    fun feed(g: Float, spin: Float) {
        receipt += 20
        val t = receipt * 1_000_000
        val before = session.candidates
        session.accept(Stream.GYRO, t, t, floatArrayOf(0f, spin, 0f))
        session.accept(Stream.ACCEL, t, t, floatArrayOf(0f, 0f, g * 9.80665f))
        if (session.candidates != before) candidate = ticket.offer(receipt, true)
    }
    repeat(25) { feed(1f, 0f) }
    check(candidate == null)
    repeat(7) { feed(.3f, 7f) }
    feed(3.2f, 0f)
    repeat(60) { feed(1f, 0f) }
    val id = checkNotNull(candidate)
    check(session.candidates == 1L && !gate.reserve(Any()))
    println("PASS optimized sequence reserves gate candidate=$id")
    check(ticket.offer(receipt, true) == null && !ticket.claim(id+1, receipt))
    check(!ticket.begin(id, receipt, 3) && ticket.claim(id, receipt) && !ticket.claim(id, receipt))
    check(ticket.begin(id, receipt, 3) && !ticket.begin(id, receipt, 3))
    println("PASS single claim and visible countdown")
    check(!ticket.permits(id, "replay", receipt+3000, true))
    println("PASS simulation cannot become live")
    ticket.close(id+1)
    check(ticket.visible && !gate.permits(Any(), "manual", receipt+3000))
    ticket.close(id)
    check(!ticket.visible && gate.rejection(false,false,0)==null)
    println("PASS stale close ignored and recovery")
    check(ticket.offer(receipt,false)==null)
    val late = checkNotNull(ticket.offer(receipt,true))
    check(!ticket.claim(late,receipt+3001))
    ticket.close(late)
    println("PASS invalid policy and expired claim")
    val live = checkNotNull(ticket.offer(++receipt, true, liveSensor = true))
    check(ticket.claim(live,receipt) && ticket.begin(live,receipt,5))
    check(!ticket.permits(live,"a",receipt+4999,true))
    check(!ticket.permits(live,"a",receipt+5000,false))
    check(!ticket.permits(live+1,"a",receipt+5000,true))
    println("PASS live countdown, revoked permission and stale token")
    check(ticket.permits(live,"a",receipt+5000,true))
    check(ticket.permits(live,"a",receipt+5100,true))
    check(!ticket.permits(live,"b",receipt+5100,true))
    check(!ticket.permits(live,"a",receipt+32001,true))
    ticket.close(live)
    check(!ticket.permits(live,"a",receipt+5200,true))
    println("PASS one live event with multiple recipients, expiry and close")
    for (other in listOf("manual","voice","widget","tile","shake","cooldown")) {
        val host = Any()
        if (other == "manual" || other == "voice") check(gate.reserve(host))
        val eligible = gate.rejection(other == "widget" || other == "tile",
            other == "shake", if (other == "cooldown") 1L else 0L) == null
        check(ticket.offer(receipt,eligible) == null)
        gate.release(host)
        val again = checkNotNull(ticket.offer(++receipt,true))
        check(gate.rejection(false,false,0) != null)
        ticket.close(again)
        println("PASS mutual exclusion $other")
    }
}
