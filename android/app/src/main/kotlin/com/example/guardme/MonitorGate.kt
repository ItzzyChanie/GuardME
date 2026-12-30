package com.example.guardme

/** Main-thread session identity. Preference is deliberately absent from the start decision. */
internal class MonitorGate {
    private var epoch = 0L
    private var lastEnd = -1L
    var enabled = false
        private set

    fun begin(configured: Boolean, foreground: Boolean, occupied: Boolean): Long? {
        if (enabled || !configured || !foreground || occupied) return null
        enabled = true
        lastEnd = -1
        return ++epoch
    }

    fun valid(token: Long) = enabled && epoch == token
    fun stop() { enabled = false }

    fun accept(token: Long, event: AudioSession.Result): Boolean {
        if (!valid(token) || event.end <= lastEnd) return false
        lastEnd = event.end
        val d = event.verdict.decision ?: return false
        return !event.limited && event.clipped == 0 && d.outcome == Outcome.CANDIDATE &&
            d.category == Category.PERSONAL && d.phrase?.enrollmentEligible == true
    }
}

/** Reads the authenticated profile once per explicit start. The monitor owns its copy. */
internal fun VoiceVault.personalBank(exclusions: Exclusions? = null): TemplateLibrary? {
    val profile = load() ?: return null
    return profile.use {
        val bank = TemplateLibrary()
        try {
            for (take in profile.takes) check(bank.add(take) == Update.OK)
            check(bank.availability(profile.phrase).personal == 3)
            exclusions?.attach(profile, bank)
            bank
        } catch (e: Exception) {
            bank.close()
            throw e
        }
    }
}
