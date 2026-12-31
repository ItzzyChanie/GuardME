package com.example.guardme

import android.hardware.*
import android.os.Handler
import android.os.Looper
import android.os.SystemClock.*
import io.flutter.plugin.common.MethodChannel

// Activity-scoped opt-in. No receiver, service, wake lock or persisted arming.
internal class FallMonitor(private val host: MainActivity, private val channel: MethodChannel) : SensorPort {
    private val manager = host.getSystemService(SensorManager::class.java)
    private fun sensor(stream: Stream) = manager?.getDefaultSensor(
        if (stream == Stream.ACCEL) Sensor.TYPE_ACCELEROMETER else Sensor.TYPE_GYROSCOPE)
    override fun maximumRange(stream: Stream) = sensor(stream)?.maximumRange
    private val available get() = Stream.entries.all { (maximumRange(it) ?: 0f) > 0f }
    private val owner = Qualification(this)
    private val ticket = ImpactTicket(sosGate)
    private val handler = Handler(Looper.getMainLooper())
    private var listener: SensorEventListener? = null
    private var testing = true
    private var configured = false
    private var authorized = false
    private var seconds = 3

    @Suppress("DEPRECATION")
    private fun liveAllowed(): Boolean {
        if (testing || !authorized || !available ||
            host.applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE != 0) return false
        return try {
            host.packageManager.getPackageInfo("dev.guardme.replay", 0)
            false
        } catch (_: android.content.pm.PackageManager.NameNotFoundException) {
            true
        } catch (_: Exception) {
            false
        }
    }

    fun permitsSms(id: Long, event: String) =
        ticket.permits(id, event, elapsedRealtime(), eligible && liveAllowed())

    private var enabled = false
    private var busy = false
    private var failed = false
    private var started = 0L
    private var paired = 0L
    private val eligible get() = enabled && configured && (testing || authorized) && !busy && host.voicePresentation

    override fun register(session: SensorSession, stream: Stream, periodUs: Int, latencyUs: Int): Boolean {
        val device = sensor(stream) ?: return false
        val liveSession = !testing && liveAllowed()
        if (!testing && !liveSession) return false
        val receiver = listener ?: object : SensorEventListener {
            override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
            override fun onSensorChanged(event: SensorEvent) {
                if (!session.active) return
                val kind = when (event.sensor.type) {
                    Sensor.TYPE_ACCELEROMETER -> Stream.ACCEL
                    Sensor.TYPE_GYROSCOPE -> Stream.GYRO
                    else -> return
                }
                val now = elapsedRealtimeNanos()
                val before = session.pairs
                val hits = session.candidates
                val breaks = session.breaks
                session.accept(kind, event.timestamp, now, event.values)
                if (session.breaks != breaks) paired = 0
                if (session.pairs != before) paired = now
                if (session.candidates != hits && eligible && !host.sosBlocked()) {
                    val id = ticket.offer(elapsedRealtime(), testing || (liveSession && liveAllowed()), liveSession) ?: return
                    owner.stop()
                    channel.invokeMethod("candidate", id)
                    handler.postDelayed({
                        if (ticket.id == id && !ticket.visible) finish(id, true)
                    }, 3000L)
                }
            }
        }.also { listener = it }
        return manager?.registerListener(receiver, device, periodUs, latencyUs) == true
    }

    override fun unregister(session: SensorSession) {
        listener?.let { manager?.unregisterListener(it) }
        listener = null
        paired = 0
    }

    fun reconcile() {
        if (!eligible || ticket.id != null) {
            owner.stop()
            if (!eligible) interrupt()
        } else if (listener == null) {
            started = elapsedRealtimeNanos()
            failed = !owner.start(started, Guardian.fallSensitivity)
            if (failed) enabled = false
        }
    }

    fun interrupt() {
        owner.stop()
        ticket.id?.let { finish(it, true, false) }
    }

    private fun finish(id: Long, notify: Boolean, resume: Boolean = true) {
        if (ticket.id != id) return
        stopCue()
        ticket.close(id)
        if (notify) channel.invokeMethod("interrupted", id)
        if (resume) reconcile()
    }

    fun toggle(on: Boolean, confirmedLive: Boolean) {
        failed = false
        enabled = on && configured && available && host.voicePresentation &&
            (if (testing) !confirmedLive else confirmedLive && liveAllowed())
        reconcile()
    }

    fun state(): Map<String,Any> {
        val now = elapsedRealtimeNanos()
        val label = when {
            !available || failed -> "Unavailable"
            !enabled -> "Off"
            ticket.id != null -> "SOS in progress"
            listener == null || !eligible -> "Paused"
            paired != 0L && now - paired < 1_000_000_000L -> if (testing) "Monitoring - Test" else "Monitoring"
            now - started < 1_000_000_000L -> "Starting"
            else -> "Paused"
        }
        return mapOf("fall" to enabled, "fallAvailable" to available,
            "fallTest" to testing, "fallLive" to (configured && !testing && liveAllowed()), "fallStatus" to label)
    }

    init {
        channel.setMethodCallHandler { call, result ->
            val id = (call.arguments as? Number)?.toLong() ?: -1L
            when (call.method) {
                "policy" -> {
                    val mode = call.argument<Boolean>("test")
                    val consent = call.argument<Boolean>("authorized") == true
                    val duration = call.argument<Int>("seconds")
                    if (mode != testing || consent != authorized || duration != seconds) {
                        enabled = false
                        interrupt()
                    }
                    configured = mode != null && duration in listOf(3, 5, 10)
                    testing = mode != false
                    authorized = consent
                    seconds = duration ?: 3
                    reconcile()
                }
                "disarm" -> toggle(false, false)
                "busy" -> {
                    busy = call.arguments == true
                    reconcile()
                }
                "claim" -> return@setMethodCallHandler result.success(
                    eligible && ticket.claim(id, elapsedRealtime()))
                "visible" -> {
                    val token = call.argument<Number>("id")?.toLong() ?: -1L
                    val seconds = call.argument<Int>("seconds")
                    val ready = eligible && call.argument<Boolean>("test") == testing &&
                        seconds == this.seconds && (testing || liveAllowed()) && ticket.begin(token, elapsedRealtime(), seconds)
                    if (ready) {
                        playCue()
                        handler.postDelayed({ if (ticket.id == token) stopCue() }, countdownMs(seconds))
                    }
                    return@setMethodCallHandler result.success(ready)
                }
                "valid" -> return@setMethodCallHandler result.success(eligible && ticket.visible && ticket.id == id)
                "finish" -> finish(id, false)
                else -> return@setMethodCallHandler result.notImplemented()
            }
            result.success(null)
        }
    }

    fun destroy() {
        enabled = false
        interrupt()
        handler.removeCallbacksAndMessages(null)
        channel.setMethodCallHandler(null)
    }

    private var cue: android.media.Ringtone? = null
    private fun stopCue() {
        runCatching { cue?.stop() }
        cue = null
    }

    private fun playCue() {
        runCatching {
            val audio = host.getSystemService(android.media.AudioManager::class.java) ?: return
            val notices = host.getSystemService(android.app.NotificationManager::class.java) ?: return
            val uri = android.media.RingtoneManager.getDefaultUri(android.media.RingtoneManager.TYPE_NOTIFICATION)
            if (!allowCue(GuardianService.allowed(host),
                    audio.ringerMode == android.media.AudioManager.RINGER_MODE_NORMAL,
                    audio.getStreamVolume(android.media.AudioManager.STREAM_NOTIFICATION),
                    notices.currentInterruptionFilter == android.app.NotificationManager.INTERRUPTION_FILTER_ALL,
                    notices.areNotificationsEnabled())) return
            cue = android.media.RingtoneManager.getRingtone(host, uri) ?: return
            cue?.audioAttributes = android.media.AudioAttributes.Builder()
                .setUsage(android.media.AudioAttributes.USAGE_NOTIFICATION).build()
            cue?.play()
        }.onFailure { stopCue() }
    }
}
