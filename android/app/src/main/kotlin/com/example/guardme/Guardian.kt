package com.example.guardme

import android.app.*
import android.content.*
import android.os.PowerManager
import android.hardware.*
import android.os.Build
import android.os.SystemClock.*
import kotlin.math.sqrt

// Activity, service, receiver and SensorManager callbacks all use the main looper.
object Guardian : SensorEventListener {
    private lateinit var app: Context
    private lateinit var manager: SensorManager
    private val sensor by lazy { manager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER) }
    private val prefs by lazy { app.getSharedPreferences("guardian", Context.MODE_PRIVATE) }
    private val motion get() = prefs.getBoolean("motion", false)
    private val background get() = prefs.getBoolean("background", false)
    private val intent get() = Intent(app, GuardianService::class.java)
    private val stats = MotionStats()
    private val detector = ShakeDetector()
    internal val fallSensitivity get() = sensitivity
    private var sensitivity = "Medium"
    private var supervised = false
    private var lease: PowerManager.WakeLock? = null
    private var leaseUsed = false

    fun trialMode(value: Boolean) {
        supervised = value
    }

    fun sensitivity(value: String) {
        if (value !in listOf("Low", "Medium", "High")) return
        sensitivity = value
        detector.reset()
        prefs.edit().putString("sensitivity", value).apply()
    }

    private fun power() {
        if (!registered || !service || !background || !motion) {
            lease?.let {
                if (it.isHeld) it.release()
                mark("bounded wake lock released")
            }
            lease = null
            leaseUsed = false
        } else if (!leaseUsed && sensor?.isWakeUpSensor == false) {
            leaseUsed = true
            try {
                lease = app.getSystemService(PowerManager::class.java)!!
                    .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "GuardME:Shake")
                lease!!.acquire(10 * 60_000L)
                mark("bounded wake lock acquired")
            } catch (_: SecurityException) {
                reason = "Wake lock unavailable"
            }
        }
    }
    private var visible = false
    private var registered = false
    private var starting = false
    private var service = false
    private var reason = ""
    private val screen = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            val now = elapsedRealtimeNanos()
            val up = uptimeMillis()
            val held = lease?.isHeld == true
            when (intent.action) {
                Intent.ACTION_SCREEN_OFF -> stats.screenOff(now, up, held)
                Intent.ACTION_SCREEN_ON -> stats.screenOn(now, up, held)
            }
            stats.mark("${intent.action} appHeld=$held", now, up)
        }
    }

    fun init(context: Context) {
        if (::app.isInitialized) return
        app = context.applicationContext
        manager = app.getSystemService(SensorManager::class.java)
        sensitivity = prefs.getString("sensitivity", "Medium") ?: "Medium"
    }

    private fun mark(label: String) = stats.mark(label, elapsedRealtimeNanos(), uptimeMillis())

    fun visibility(show: Boolean) {
        visible = show
        mark(if (show) "visible" else "hidden")
        reconcile("app hidden")
        if (show) ensureService()
    }

    fun configure(key: String, enabled: Boolean) {
        require(key == "motion" || key == "background")
        prefs.edit().putBoolean(key, enabled).apply()
        if (!enabled) ShakeAlert.stop()
        detector.reset()
        reason = ""
        reconcile("$key disabled")
        power()
        if (!motion || !background) {
            if (service) app.stopService(intent)
        } else ensureService()
    }

    private fun ensureService() {
        if (!visible || !motion || !background || service || starting || !registered) return
        if (!GuardianService.allowed(app)) {
            reason = "Allow notifications for background monitoring"
            return
        }
        try {
            starting = true
            if (Build.VERSION.SDK_INT >= 26) app.startForegroundService(intent)
            else app.startService(intent)
        } catch (_: RuntimeException) {
            starting = false
            reason = "Service start blocked"
            mark(reason)
        }
    }

    fun started(): Boolean {
        starting = false
        service = true
        mark("service started")
        if (!motion || !background) return false
        reconcile("service started")
        power()
        return registered
    }

    fun stopped(failed: Boolean) {
        service = false
        starting = false
        if (failed || (motion && background)) reason = "Background service interrupted"
        mark("service stopped $reason")
        reconcile("service stopped")
        power()
    }

    private fun reconcile(why: String) {
        val wanted = motion && (visible || (background && service))
        if (wanted == registered) return
        if (wanted) {
            val device = sensor
            if (device == null || !manager.registerListener(this, device, 20000, 0)) {
                reason = "Accelerometer unavailable"
                mark(reason)
                return
            }
            registered = true
            detector.reset()
            stats.begin(elapsedRealtimeNanos(), uptimeMillis())
            app.registerReceiver(screen, IntentFilter(Intent.ACTION_SCREEN_OFF).apply {
                addAction(Intent.ACTION_SCREEN_ON)
                addAction(Intent.ACTION_USER_PRESENT)
                addAction(Intent.ACTION_POWER_CONNECTED)
                addAction(Intent.ACTION_POWER_DISCONNECTED)
            })
        } else {
            manager.unregisterListener(this)
            app.unregisterReceiver(screen)
            registered = false
            detector.reset()
            power()
            if (reason.isEmpty()) reason = why
            mark("unregistered $why")
        }
    }

    override fun onSensorChanged(event: SensorEvent) {
        if (!registered) return
        val now = elapsedRealtimeNanos()
        val (x,y,z) = event.values
        val stalled = stats.callback != 0L && now - stats.callback > 250_000_000L
        stats.sample(event.timestamp, now, uptimeMillis(), sqrt((x*x+y*y+z*z).toDouble()),
            held = stalled && lease?.isHeld == true)
        if (detector.sample(event.timestamp, now, x.toDouble(), y.toDouble(), z.toDouble(), sensitivity))
            ShakeAlert.detect(detector.durationMs, (now-event.timestamp)/1_000_000, background && service)
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}

    fun state() = mapOf(
        "sensitivity" to sensitivity, "awake" to (lease?.isHeld == true),
        "notifications" to GuardianService.allowed(app), "motion" to motion, "background" to background, "service" to service,
        "available" to (sensor != null), "registered" to registered,
        "active" to (registered && stats.total > 0 && elapsedRealtimeNanos()-stats.callback < 1_000_000_000L),
        "count" to stats.total, "hz" to stats.hz, "magnitude" to stats.magnitude,
        "gaps" to stats.gaps, "stalls" to stats.stalls, "reason" to reason
    )

    fun dump(out: java.io.PrintWriter) {
        ShakeAlert.dump(out)
        out.println("Guardian ${state()}")
        if (app.applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE == 0) {
            if (supervised) stats.dump(out, elapsedRealtimeNanos(), uptimeMillis(), summaryOnly = true)
            return
        }
        out.println("sensor=${sensor?.name} range=${sensor?.maximumRange} resolution=${sensor?.resolution} " +
            "wake=${manager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER,true)?.name} " +
            "fifo=${sensor?.fifoMaxEventCount} requestedHz=50")
        stats.dump(out, elapsedRealtimeNanos(), uptimeMillis())
    }
}

class GuardianService : Service() {
    companion object {
        private const val CHANNEL = "guardian_motion"
        fun allowed(context: Context): Boolean {
            val nm = context.getSystemService(NotificationManager::class.java)
            if (Build.VERSION.SDK_INT >= 33 && context.checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) !=
                android.content.pm.PackageManager.PERMISSION_GRANTED) return false
            if (!nm.areNotificationsEnabled()) return false
            // Missing channels can be created on first use. A disabled one cannot.
            return Build.VERSION.SDK_INT < 26 || listOf(CHANNEL, "shake_review").none {
                nm.getNotificationChannel(it)?.importance == NotificationManager.IMPORTANCE_NONE
            }
        }
    }

    private var failed = false
    override fun onBind(intent: Intent?) = null

    override fun onCreate() {
        super.onCreate()
        Guardian.init(this)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == "stop") {
            Guardian.configure("motion", false)
            stopSelf()
            return START_NOT_STICKY
        }
        try {
            val stop = PendingIntent.getService(this, 0,
                Intent(this, GuardianService::class.java).setAction("stop"), PendingIntent.FLAG_IMMUTABLE)
            val open = PendingIntent.getActivity(this, 0,
                Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
            val builder = if (Build.VERSION.SDK_INT >= 26) {
                getSystemService(NotificationManager::class.java).createNotificationChannel(
                    NotificationChannel(CHANNEL, "Motion monitoring", NotificationManager.IMPORTANCE_LOW))
                Notification.Builder(this, CHANNEL)
            } else Notification.Builder(this)
            if (Build.VERSION.SDK_INT >= 31) builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
            startForeground(4104, builder.setSmallIcon(android.R.drawable.ic_menu_compass)
                .setContentTitle("GuardME motion monitoring")
                .setContentText("Shake monitoring · Tap an alert to start SOS")
                .setContentIntent(open).setOngoing(true)
                .addAction(android.R.drawable.ic_media_pause, "Stop Monitoring", stop).build())
            if (!allowed(this) || !Guardian.started()) stopSelf()
        } catch (_: RuntimeException) {
            failed = true
            stopSelf()
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        Guardian.stopped(failed)
        super.onDestroy()
    }

    override fun dump(fd: java.io.FileDescriptor, writer: java.io.PrintWriter, args: Array<out String>?) {
        Guardian.dump(writer)
    }
}
