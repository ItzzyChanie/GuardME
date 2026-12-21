package com.example.guardme

// Shared by both Flutter engines and the sensor callback, on the main looper.
internal class SosGate {
    private var owner: Any? = null
    private var interrupted = false
    private var start: Long? = null
    private var event: String? = null

    fun rejection(tile: Boolean, shake: Boolean, remaining: Long): String? = when {
        remaining > 0 -> "SOS cooldown. Try again in ${(remaining + 999) / 1000} seconds."
        owner != null || tile || shake -> "SOS already in progress. No new alert started."
        else -> null
    }

    fun reserve(host: Any): Boolean {
        if (owner != null) return false
        owner = host
        interrupted = false
        return true
    }

    fun begin(host: Any, now: Long): Boolean {
        if (owner !== host || interrupted || start != null) return false
        start = now
        return true
    }

    fun interrupt(host: Any) {
        if (owner === host) interrupted = true
    }

    fun permits(host: Any, id: String, now: Long): Boolean {
        val since = start ?: return false
        if (owner !== host || interrupted || now - since !in 3000L..30000L) return false
        if (event == null) event = id
        return event == id
    }

    fun release(host: Any) {
        if (owner !== host) return
        owner = null
        start = null
        event = null
    }
}

internal val sosGate = SosGate()
