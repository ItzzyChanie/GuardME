package com.example.guardme

// Main-looper reservation. This owner is never an Activity or a voice session.
internal class ImpactTicket(private val gate: SosGate) {
    var id: Long? = null
        private set
    private var live = false
    private var expires = 0L
    private var claimed = false
    var visible = false
        private set

    fun offer(now: Long, eligible: Boolean, liveSensor: Boolean = false): Long? {
        if (!eligible || id != null || !gate.reserve(this)) return null
        live = liveSensor
        id = now
        expires = now + 3000L
        return id
    }

    fun claim(token: Long, now: Long): Boolean {
        if (id != token || claimed || now > expires) return false
        claimed = true
        return true
    }

    fun begin(token: Long, now: Long, seconds: Int?): Boolean {
        if (!claimed || id != token || visible || now > expires || !gate.begin(this, now, seconds)) return false
        visible = true
        return true
    }

    fun permits(token: Long, event: String, now: Long, authorized: Boolean): Boolean =
        authorized && live && visible && id == token && gate.permits(this, event, now)

    fun close(token: Long) {
        if (token != id) return
        gate.release(this)
        live = false
        id = null
        claimed = false
        visible = false
    }
}
