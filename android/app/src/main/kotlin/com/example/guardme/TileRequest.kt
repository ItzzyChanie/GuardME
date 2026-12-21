package com.example.guardme

// Only the main looper owns this state. An unlock callback can authorize a
// fresh launch, never a countdown, and never a different or expired tap.
internal class TileRequest {
    enum class Route { DIRECT, UNLOCK, NORMAL }
    private var token: String? = null
    private var route: Route? = null
    private var until = 0L
    fun busy(now: Long, freshUnlockedTap: Boolean = false) =
        token != null && now < until && !(freshUnlockedTap && route == Route.UNLOCK)

    fun begin(id: String, locked: Boolean, allowed: Boolean, now: Long): Route? {
        // Android sends no callback when the PIN prompt is dismissed. A fresh
        // tap after unlocking supersedes the old request and invalidates its ID.
        if (busy(now, !locked)) return null
        token = id
        route = when {
            !locked -> Route.NORMAL
            allowed -> Route.DIRECT
            else -> Route.UNLOCK
        }
        until = now + if (route == Route.UNLOCK) 30000L else 10000L
        return route
    }

    fun requireUnlock(id: String, now: Long): Boolean {
        if (token != id || route != Route.DIRECT || now >= until) return false
        route = Route.UNLOCK
        until = now + 30000L
        return true
    }

    fun unlocked(id: String, now: Long): Boolean {
        if (token != id || route != Route.UNLOCK || now >= until) return false
        route = Route.NORMAL
        until = now + 10000L
        return true
    }

    fun consume(id: String?, direct: Boolean, locked: Boolean, allowed: Boolean, now: Long): Boolean {
        if (id == null || token != id || now >= until) return false
        if (route != (if (direct) Route.DIRECT else Route.NORMAL)) return false
        token = null
        return if (direct) allowed else !locked
    }

    fun cancel(id: String, expected: Route): Boolean {
        if (token != id || route != expected) return false
        token = null
        return true
    }
}
