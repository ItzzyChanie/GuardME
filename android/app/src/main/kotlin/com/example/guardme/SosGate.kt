package com.example.guardme

// Shared by both Flutter engines and the sensor callback, on the main looper.
internal fun countdownMs(seconds: Any?): Long = when (seconds) {
    5 -> 5000L
    10 -> 10000L
    else -> 3000L
}

internal class SosGate {
    private var minimum = 3000L
    private var owner: Any? = null
    private var interrupted = false
    private var start: Long? = null
    private var event: String? = null

    fun rejection(tile: Boolean, shake: Boolean, remaining: Long): String? = when {
        remaining > 0 -> "Next SOS in ${(remaining + 999) / 1000} ${if (remaining <= 1000) "second" else "seconds"}."
        owner != null || tile || shake -> "SOS already in progress. No new alert started."
        else -> null
    }

    fun reserve(host: Any): Boolean {
        if (owner != null) return false
        owner = host
        interrupted = false
        return true
    }

    fun begin(host: Any, now: Long, seconds: Any? = 3): Boolean {
        if (owner !== host || interrupted || start != null) return false
        minimum = countdownMs(seconds)
        start = now
        return true
    }

    fun interrupt(host: Any) {
        if (owner === host) interrupted = true
    }

    fun permits(host: Any, id: String, now: Long): Boolean {
        val since = start ?: return false
        if (owner !== host || interrupted || now - since !in minimum..(minimum + 27000L)) return false
        if (event == null) event = id
        return event == id
    }

    fun permitsVoice(host: Any, reserved: Long?, candidate: Long, test: Boolean,
                     validSession: Boolean, id: String, now: Long): Boolean =
        !test && validSession && reserved == candidate && permits(host, id, now)

    fun release(host: Any) {
        if (owner !== host) return
        owner = null
        start = null
        event = null
    }
}

internal val sosGate = SosGate()
