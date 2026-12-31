package com.example.guardme

import android.Manifest
import android.content.*
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.os.Build
import android.os.SystemClock
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.telephony.*
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel.Result

private const val GAP_MS = 30_000L

// Gate events, not recipients. Same-event replay is checked separately.
internal fun smsWaitMs(previous: String?, event: String?, ageMs: Long): Long =
    if (previous == null || previous == event) 0L
    else GAP_MS - ageMs.coerceIn(0L, GAP_MS)

private val consumed = mutableSetOf<String>()

internal fun Context.remainingGap(event: String? = null): Long {
    val prefs = getSharedPreferences("sms_setup", Context.MODE_PRIVATE)
    val previous = prefs.getString("lastSmsEvent", null)
    val boot = Settings.Global.getInt(contentResolver, Settings.Global.BOOT_COUNT, -1)
    val elapsed = SystemClock.elapsedRealtime()
    val last = prefs.getLong("lastSmsElapsed", 0)
    val age = if (boot >= 0 && boot == prefs.getInt("lastSmsBoot", -1) && elapsed >= last)
        elapsed - last
    else maxOf(elapsed, System.currentTimeMillis() - prefs.getLong("lastSmsWall", 0))
    return smsWaitMs(previous, event, age)
}

private var lastNotice: android.widget.Toast? = null

internal fun Context.sosBlocked(freshUnlockedTap: Boolean = false): Boolean {
    val tile = Tap.active || Tap.request.busy(SystemClock.elapsedRealtime(), freshUnlockedTap)
    val reason = sosGate.rejection(tile, ShakeAlert.pending, remainingGap()) ?: return false
    Tap.record("blocked $reason")
    // Replace stale time estimates instead of queueing them on rapid retries.
    lastNotice?.cancel()
    lastNotice = android.widget.Toast.makeText(applicationContext, reason,
        android.widget.Toast.LENGTH_SHORT).also { it.show() }
    return true
}

@Suppress("DEPRECATION")
class EmergencySms(private val activity: SosHost) {
    private val permission = Manifest.permission.SEND_SMS
    private val prefs = activity.getSharedPreferences("sms_setup", Context.MODE_PRIVATE)
    private var pending: Result? = null
    private val debug get() = activity.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0

    private fun permissionState() = when {
        activity.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED -> "granted"
        !prefs.getBoolean("asked", false) -> "unrequested"
        activity.shouldShowRequestPermissionRationale(permission) -> "denied"
        else -> "restricted"
    }

    private fun service(): String {
        val feature = if (Build.VERSION.SDK_INT >= 33) PackageManager.FEATURE_TELEPHONY_MESSAGING
            else PackageManager.FEATURE_TELEPHONY
        if (!activity.packageManager.hasSystemFeature(feature) ||
            activity.getSystemService(TelephonyManager::class.java)?.isSmsCapable != true) return "unsupported"
        if (Settings.Global.getInt(activity.contentResolver, Settings.Global.AIRPLANE_MODE_ON, 0) != 0) return "radio"
        val sub = SubscriptionManager.getDefaultSmsSubscriptionId()
        if (sub < 0 || sub == Int.MAX_VALUE) return "subscription"
        val tel = activity.getSystemService(TelephonyManager::class.java)!!.createForSubscriptionId(sub)
        if (tel.simState != TelephonyManager.SIM_STATE_READY) return "sim"
        return "ready"
    }

    private fun bootCount() = Settings.Global.getInt(
        activity.contentResolver, Settings.Global.BOOT_COUNT, -1)

    private fun waitMs(event: String?) = activity.remainingGap(event)

    private fun status(event: String? = null): Map<String, Any> {
        val sub = SubscriptionManager.getDefaultSmsSubscriptionId()
        val state = service()
        val result = mutableMapOf<String, Any>("waitMs" to waitMs(event),
            "permission" to permissionState(), "service" to state, "sub" to sub)
        // Display hints only. Never enumerate subscriptions or infer coverage.
        if (event == null && sub >= 0 && sub != Int.MAX_VALUE && state == "ready") {
            if (Build.VERSION.SDK_INT >= 29) runCatching {
                SubscriptionManager.getSlotIndex(sub).takeIf { it >= 0 }?.let { result["simSlot"] = it + 1 }
            }
            runCatching {
                activity.getSystemService(TelephonyManager::class.java)?.createForSubscriptionId(sub)
                    ?.simOperatorName?.trim()?.takeIf { it.isNotEmpty() }?.let { result["carrier"] = it }
            }
        }
        return result
    }

    fun permissionResult(code: Int): Boolean {
        if (code != 4812) return false
        val result = pending
        pending = null
        result?.success(runCatching { status() }.getOrNull())
        return true
    }

    private fun managerFor(sub: Int) = if (Build.VERSION.SDK_INT >= 31)
        activity.getSystemService(SmsManager::class.java)?.createForSubscriptionId(sub)
    else SmsManager.getSmsManagerForSubscriptionId(sub)

    fun handle(call: MethodCall, result: Result) {
        try {
            when (call.method) {
                "check" -> result.success(status(call.argument<String>("event")))
                "testMode" -> {
                    // Only an explicit switch-off can arm a new controlled attempt.
                    val arm = call.argument<Boolean>("enabled") == false
                    result.success(debug && (!arm || activity.foreground) &&
                        prefs.edit().putBoolean("profileDArmed", arm).commit())
                }
                "request" -> {
                    if (permissionState() == "granted" || service() == "unsupported" ||
                        pending != null || !activity.foreground) return result.success(status())
                    pending = result
                    prefs.edit().putBoolean("asked", true).apply()
                    activity.requestPermissions(arrayOf(permission), 4812)
                }
                "probe" -> {
                    if (!debug || service() != "ready") return result.success(null)
                    val manager = managerFor(SubscriptionManager.getDefaultSmsSubscriptionId())
                        ?: return result.success(null)
                    result.success(probeSms(activity, manager, call.argument<List<String>>("samples") ?: emptyList()))
                }
                "submit" -> result.success(submit(call))
                "results" -> {
                    val key = call.argument<String>("key")
                    result.success(attempts[key]?.parts?.mapIndexed { index, part -> part.snapshot(index) })
                }
                else -> result.notImplemented()
            }
        } catch (_: Exception) {
            if (call.method == "request") pending = null
            result.error("unavailable", "Unable to confirm SMS status", null)
        }
    }

    private fun submit(call: MethodCall): Map<String, Any> {
        fun blocked(reason: String) = mapOf("error" to reason)
        if (!activity.foreground || !activity.hasWindowFocus() ||
            call.argument<Boolean>("authorized") != true || call.argument<Boolean>("testMode") != false)
            return blocked("blocked")
        if (call.argument<String>("detector") == "impact")
            return blocked("blocked")
        val event = call.argument<String>("event") ?: return blocked("invalid")
        val widget = call.argument<Boolean>("homeScreenWidget") == true
        val tile = call.argument<Boolean>("quickSettings") == true
        val shortcut = activity is TileConfirmation
        val shake = call.argument<Boolean>("shake") == true
        if (!WidgetRequest.matchesHost(activity is WidgetConfirmation, shortcut, widget, tile, shake) ||
            (activity is TileConfirmation && (debug || !activity.canSubmit(event))))
            return blocked("cancelled")
        val voiceId = call.argument<Number>("voiceSessionId")?.toLong()
        val fallId = call.argument<Number>("fallSessionId")?.toLong()
        val impact = call.argument<String>("source") == "impact"
        if (impact || fallId != null) {
            if (!impact || fallId == null || voiceId != null || widget || tile || shake || debug ||
                activity !is MainActivity || !activity.permitsImpactSms(fallId, event))
                return blocked("cancelled")
        } else if (voiceId != null) {
            if (debug || widget || tile || shake || activity !is MainActivity ||
                !activity.permitsVoiceSms(voiceId, event)) return blocked("cancelled")
        } else if (!shortcut && !shake && !debug && !sosGate.permits(activity, event, SystemClock.elapsedRealtime()))
            return blocked("cancelled")
        if (shake && (debug || !ShakeAlert.canSubmit(event)))
            return blocked("cancelled")
        val recipient = call.argument<String>("recipient") ?: return blocked("invalid")
        val phone = call.argument<String>("phone") ?: return blocked("invalid")
        val body = call.argument<String>("body") ?: return blocked("invalid")
        if (!event.matches(Regex("[A-Za-z0-9_-]{22}==")) || recipient.isBlank() ||
            !phone.matches(Regex("\\+[1-9][0-9]{5,14}")) ||
            !(if (debug) validProfileD(body)
                else validProductionSms(body)))
            return blocked("invalid")
        if (permissionState() != "granted") return blocked(permissionState())
        val state = service()
        if (state != "ready") return blocked(state)
        val sub = SubscriptionManager.getDefaultSmsSubscriptionId()
        if (sub < 0 || sub == Int.MAX_VALUE || sub != call.argument<Int>("sub")) return blocked("subscription")
        val manager = managerFor(sub) ?: return blocked("unsupported")
        val parts = splitSms(manager, body)
        if (!fitsEmergencySms(parts.size, encodingOf(body), unitsOf(body))) return blocked("encoding")
        val fingerprint = java.security.MessageDigest.getInstance("SHA-256")
            .digest("$event:$phone".toByteArray()).contentToString()
        if (!consumed.add("$event:$recipient") || !consumed.add(fingerprint)) return blocked("duplicate")
        val attempt = SmsAttempt(event, recipient, sub, parts.size, encodingOf(body), unitsOf(body), call.argument<Int>("slot") ?: 0)
        attempts[attempt.key] = attempt
        Handler(Looper.getMainLooper()).postDelayed({ attempts.remove(attempt.key) }, 120000)
        try {
            val sent = attempt.callbacks(activity, "sent")
            val delivery = attempt.callbacks(activity, "delivery")
            if (SubscriptionManager.getDefaultSmsSubscriptionId() != sub) {
                attempt.clear()
                return blocked("subscription")
            }
            val remaining = waitMs(event)
            if (remaining > 0) {
                attempt.clear()
                return mapOf("error" to "cooldown", "waitMs" to remaining)
            }
            if (debug && !prefs.getBoolean("profileDArmed", false)) {
                attempt.clear()
                return blocked("unarmed")
            }
            if (fallId != null && (activity !is MainActivity || !activity.permitsImpactSms(fallId, event))) {
                attempt.clear()
                return blocked("cancelled")
            }
            // Native calls are serialized on the main looper. Persist before the
            // irreversible call, including when its eventual outcome is unknown.
            if (prefs.getString("lastSmsEvent", null) != event) {
                val change = prefs.edit()
                    .putString("lastSmsEvent", event)
                    .putInt("lastSmsBoot", bootCount())
                    .putLong("lastSmsElapsed", SystemClock.elapsedRealtime())
                    .putLong("lastSmsWall", System.currentTimeMillis())
                if (debug) change.putBoolean("profileDArmed", false)
                if (!change.commit()) {
                    attempt.clear()
                    return blocked("blocked")
                }
            }
            if (!shortcut) ShakeAlert.submitted() else Tap.record("native SMS handoff")
            routeSms(parts.size, sent, delivery,
                { manager.sendTextMessage(phone, null, body, sent[0], delivery[0]) },
                { manager.sendMultipartTextMessage(phone, null, parts, sent, delivery) })
        } catch (_: SecurityException) {
            attempt.clear()
            return mapOf("error" to "restricted", "exception" to "SecurityException")
        } catch (_: IllegalArgumentException) {
            attempt.clear()
            return mapOf("error" to "invalid", "exception" to "IllegalArgumentException")
        }
        return attempt.metadata()
    }
}
