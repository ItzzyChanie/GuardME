package com.example.guardme

import android.app.*
import android.content.*
import android.os.*
import java.util.UUID

// Only a recent physical gesture can create a ticket. Notification intents
// can review or cancel an existing ticket, never create an event or send SMS.
internal object ShakeAlert {
    private const val ID = 4105
    private const val CHANNEL = "shake_review"
    private const val TTL = 30_000L
    private val handler = Handler(Looper.getMainLooper())
    private var activity: MainActivity? = null
    private lateinit var app: Context
    private val notifications get() = app.getSystemService(NotificationManager::class.java)!!
    private var ticket: String? = null
    val pending get() = ticket != null
    private var review = false
    private var detected = 0L
    private var minimum = 3000L
    private var selected = 3000L
    private var countdown = 0L
    private var boundEvent: String? = null
    private var presenting = false
    private var configured = false
    private var armed = false
    private var attempts = 0
    private var gestures = 0
    private var cancelled = 0
    private val history = java.util.ArrayDeque<String>()

    fun record(message: String) {
        if (history.size >= 32) history.removeFirst()
        history.addLast("shake ms=${SystemClock.elapsedRealtime()} $message")
    }

    fun dump(out: java.io.PrintWriter) {
        out.println("shake armed=$armed gestures=$gestures presenting=$presenting cancellations=$cancelled submissions=$attempts")
        history.forEach { out.println(it) }
    }

    fun attach(host: MainActivity) {
        app = host.applicationContext
        activity = host
    }

    fun detach(host: MainActivity) {
        if (activity == host) {
            activity = null
            if (presenting) clear("activity destroyed")
        }
    }

    fun policy(enabled: Boolean, seconds: Any?) {
        selected = countdownMs(seconds)
        configured = true
        armed = enabled
    }

    private fun focused(): Boolean {
        val host = activity ?: return false
        return host.foreground && host.hasWindowFocus() &&
            app.getSystemService(PowerManager::class.java)!!.isInteractive &&
            !app.getSystemService(KeyguardManager::class.java)!!.isKeyguardLocked
    }

    private var tone: android.media.Ringtone? = null
    private fun stopCue() {
        runCatching { tone?.stop() }
        tone = null
    }

    private fun cue() {
        val current = ticket ?: return
        runCatching {
            val audio = app.getSystemService(android.media.AudioManager::class.java) ?: return
            val channel = if (Build.VERSION.SDK_INT >= 26) {
                notifications.createNotificationChannel(NotificationChannel(
                    CHANNEL, "Shake SOS alerts", NotificationManager.IMPORTANCE_HIGH))
                notifications.getNotificationChannel(CHANNEL) ?: return
            } else null
            if (!allowCue(GuardianService.allowed(app),
                    audio.ringerMode == android.media.AudioManager.RINGER_MODE_NORMAL,
                    audio.getStreamVolume(android.media.AudioManager.STREAM_NOTIFICATION),
                    notifications.currentInterruptionFilter == NotificationManager.INTERRUPTION_FILTER_ALL,
                    channel == null || (channel.importance >= NotificationManager.IMPORTANCE_DEFAULT &&
                        channel.sound != null))) return
            val uri = channel?.sound ?: android.media.RingtoneManager.getDefaultUri(
                android.media.RingtoneManager.TYPE_NOTIFICATION)
            tone = android.media.RingtoneManager.getRingtone(app, uri) ?: return
            tone?.audioAttributes = android.media.AudioAttributes.Builder()
                .setUsage(android.media.AudioAttributes.USAGE_NOTIFICATION).build()
            handler.postDelayed({ if (ticket == current) stopCue() },
                (minimum - (SystemClock.elapsedRealtime() - countdown)).coerceAtLeast(0L))
            tone?.play()
        }.onFailure { stopCue() }
    }

    private fun clear(reason: String) {
        stopCue()
        if (ticket != null) {
            record(reason)
            notifications.cancel(ID)
        }
        ticket = null
        review = false
        presenting = false
        countdown = 0L
        boundEvent = null
    }

    fun stop() = clear("monitoring stopped")

    fun detect(duration: Long, latency: Long, background: Boolean) {
        val now = SystemClock.elapsedRealtime()
        if (pending || !::app.isInitialized || !configured || app.sosBlocked()) return
        val foreground = focused()
        if (!foreground && !background) return
        val id = UUID.randomUUID().toString()
        ticket = id
        detected = now
        gestures++
        record("detected foreground=$foreground durationMs=$duration deliveryMs=$latency")
        review = foreground
        handler.postDelayed({
            if (ticket == id && !presenting) finish("expired")
        }, if (foreground) 1500L else TTL)
        if (foreground) {
            deliver()
            return
        }
        try {
            if (!GuardianService.allowed(app)) return finish("notifications blocked")
            val builder = if (Build.VERSION.SDK_INT >= 26) {
                notifications.createNotificationChannel(NotificationChannel(
                    CHANNEL, "Shake SOS alerts", NotificationManager.IMPORTANCE_HIGH))
                if (notifications.getNotificationChannel(CHANNEL)?.importance == NotificationManager.IMPORTANCE_NONE)
                    return finish("alerts blocked")
                Notification.Builder(app, CHANNEL).setTimeoutAfter(TTL)
            } else Notification.Builder(app).setPriority(Notification.PRIORITY_HIGH)
            val flags = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            val open = PendingIntent.getActivity(app, id.hashCode(),
                Intent(app, MainActivity::class.java).setAction("com.example.guardme.REVIEW")
                    .putExtra("ticket", id).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP), flags)
            val cancel = PendingIntent.getBroadcast(app, id.hashCode(),
                Intent(app, CancelShake::class.java).putExtra("ticket", id), flags)
            notifications.notify(ID, builder.setSmallIcon(android.R.drawable.ic_dialog_alert)
                .setContentTitle("Shake detected")
                .setContentText("Tap to start a ${selected / 1000}-second SOS countdown. No SMS until opened.")
                .setCategory(Notification.CATEGORY_ALARM)
                .setVisibility(Notification.VISIBILITY_PUBLIC)
                .setDeleteIntent(cancel).setContentIntent(open)
                .addAction(android.R.drawable.ic_delete, "Cancel SOS", cancel)
                .addAction(android.R.drawable.ic_menu_view, "Review SOS", open).build())
            record("notification posted")
        } catch (_: RuntimeException) {
            finish("notification unavailable")
        }
    }

    fun open(intent: Intent?) {
        val id = intent?.getStringExtra("ticket") ?: return
        if (id == ticket && !presenting && SystemClock.elapsedRealtime()-detected < TTL) {
            review = true
            deliver()
        }
    }

    fun cancel(id: String?) {
        if (id != null && id == ticket && !presenting) finish("notification cancelled")
    }

    fun deliver() {
        if (!review || ticket == null || presenting || !focused()) return
        if (SystemClock.elapsedRealtime()-detected >= TTL) return finish("expired")
        val current = ticket
        presenting = true
        notifications.cancel(ID)
        handler.postDelayed({
            if (ticket == current && presenting && countdown == 0L) finish("no visible countdown")
        }, 2500L)
        activity?.shakeChannel?.invokeMethod("shake", null)
    }

    fun begin(seconds: Any?): Boolean {
        if (!presenting || countdown != 0L || !focused() || !configured ||
            SystemClock.elapsedRealtime()-detected >= TTL) return false
        minimum = countdownMs(seconds)
        countdown = SystemClock.elapsedRealtime()
        cue()
        record("countdown presentationMs=${countdown-detected}")
        return true
    }

    fun canSubmit(event: String): Boolean {
        if (!presenting || !armed || !focused() || countdown == 0L ||
            SystemClock.elapsedRealtime()-countdown !in minimum..(minimum + 17000L)) return false
        if (boundEvent == null) boundEvent = event
        return boundEvent == event
    }

    fun submitted() {
        attempts++
        record("native SMS handoff")
    }

    fun finish(reason: String) {
        if (ticket == null) return
        if (reason.contains("cancel")) cancelled++
        clear(reason)
    }

    fun focusLost() {
        if (presenting) finish("cancelled on focus loss")
    }
}

class CancelShake : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        ShakeAlert.cancel(intent.getStringExtra("ticket"))
    }
}
