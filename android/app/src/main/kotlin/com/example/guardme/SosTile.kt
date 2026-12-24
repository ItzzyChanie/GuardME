package com.example.guardme

import android.app.KeyguardManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.*
import android.service.quicksettings.TileService
import android.view.WindowManager.LayoutParams
import android.widget.Toast
import com.example.guardme.TileRequest.Route
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

private val Context.lockedNow get() = getSystemService(KeyguardManager::class.java)!!.isKeyguardLocked
private val Context.preferences get() = getSharedPreferences("tile", Context.MODE_PRIVATE)
private val Context.optedIn get() = preferences.getBoolean("allow", false)
private fun Context.notice() = Toast.makeText(this, "SOS unavailable. Unlock and open GuardME.", Toast.LENGTH_LONG).show()

// Main looper only. A restored task or an expired launch cannot replay a tap.
internal object Tap {
    val request = TileRequest()
    var active = false
    private val events = java.util.ArrayDeque<String>()
    fun record(label: String) {
        if (events.size == 48) events.removeFirst()
        events.addLast("tile ${SystemClock.elapsedRealtime()} $label")
    }
    fun dump(out: java.io.PrintWriter) = events.forEach { out.println(it) }
}

class SosTile : TileService() {
    override fun dump(fd: java.io.FileDescriptor?, writer: java.io.PrintWriter, args: Array<out String>?) {
        Tap.dump(writer)
    }
    override fun onClick() {
        super.onClick()
        if (sosBlocked(freshUnlockedTap = !lockedNow)) return
        val id = java.util.UUID.randomUUID().toString()
        val route = Tap.request.begin(id, lockedNow, optedIn, SystemClock.elapsedRealtime()) ?: return
        Tap.record("tap route=$route")
        if (route == Route.UNLOCK) authenticate(id) else launch(id, route)
    }

    private fun authenticate(id: String) {
        Tap.record("waiting for authentication")
        Handler(Looper.getMainLooper()).postDelayed({
            if (Tap.request.cancel(id, Route.UNLOCK)) Tap.record("unlock expired")
        }, 30000L)
        try {
            unlockAndRun {
                if (Tap.request.unlocked(id, SystemClock.elapsedRealtime())) {
                    Tap.record("authentication callback")
                    awaitDismissal(id)
                }
            }
        } catch (_: Exception) {
            if (Tap.request.cancel(id, Route.UNLOCK)) notice()
        }
    }

    // On Vivo the successful PIN callback can precede keyguard dismissal.
    // Only the authenticated callback starts this short, one-use wait.
    private fun awaitDismissal(id: String) {
        val app = applicationContext
        val handler = Handler(Looper.getMainLooper())
        val deadline = SystemClock.elapsedRealtime() + 4000L
        val receiver = object : BroadcastReceiver() {
            private var done = false
            fun checkDismissal(cancel: Boolean = false) {
                if (done) return
                val stop = cancel || SystemClock.elapsedRealtime() >= deadline ||
                    !app.getSystemService(PowerManager::class.java)!!.isInteractive
                if (!stop && (app.lockedNow ||
                        app.getSystemService(KeyguardManager::class.java)!!.isDeviceLocked)) return
                done = true
                app.unregisterReceiver(this)
                handler.removeCallbacksAndMessages(null)
                if (stop) {
                    Tap.record("dismissal unavailable")
                    if (Tap.request.cancel(id, Route.NORMAL)) app.notice()
                } else {
                    Tap.record("keyguard dismissed")
                    launch(id, Route.NORMAL)
                }
            }

            override fun onReceive(context: Context, intent: Intent) {
                if (intent.action == Intent.ACTION_USER_PRESENT) checkDismissal()
                if (intent.action == Intent.ACTION_SCREEN_OFF) checkDismissal(cancel = true)
            }
        }
        val filter = IntentFilter(Intent.ACTION_USER_PRESENT).apply {
            addAction(Intent.ACTION_SCREEN_OFF)
        }
        try {
            if (Build.VERSION.SDK_INT >= 33) {
                app.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else app.registerReceiver(receiver, filter)
        } catch (_: Exception) {
            if (Tap.request.cancel(id, Route.NORMAL)) app.notice()
            return
        }
        // Cover an already delivered USER_PRESENT during the exit animation.
        handler.postDelayed({ receiver.checkDismissal() }, 750L)
        handler.postDelayed({ receiver.checkDismissal(cancel = true) }, 4000L)
        receiver.checkDismissal()
    }

    @Suppress("DEPRECATION")
    private fun launch(id: String, route: Route) {
        Handler(Looper.getMainLooper()).postDelayed({
            if (Tap.request.cancel(id, route)) {
                Tap.record("launch expired $route")
                notice()
            }
        }, 10000)
        val direct = route == Route.DIRECT
        val target = if (direct) LockedTileConfirmation::class.java else TileConfirmation::class.java
        val launch = Intent(this, target)
            .putExtra("tap", id).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        try {
            if (direct) {
                startActivity(launch)
            } else if (Build.VERSION.SDK_INT >= 34) {
                startActivityAndCollapse(PendingIntent.getActivity(this, 0, launch,
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
            } else startActivityAndCollapse(launch)
        } catch (e: Exception) {
            Tap.record("launch refused ${e.javaClass.simpleName}")
            if (direct && lockedNow && Tap.request.requireUnlock(id, SystemClock.elapsedRealtime())) {
                authenticate(id)
            } else if (Tap.request.cancel(id, route)) notice()
        }
    }
}

abstract class SosHost : FlutterActivity() {
    private var history: MethodChannel? = null

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        history?.let { EmergencyHistory.detach(it) }
        history = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    protected val sms by lazy { EmergencySms(this) }
    protected val tilePrefs get() = preferences
    protected val locked get() = lockedNow
    protected val lockAllowed get() = optedIn
    var foreground = false
        private set

    override fun onResume() {
        super.onResume()
        foreground = true
    }

    override fun onPause() {
        foreground = false
        super.onPause()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        history = MethodChannel(messenger, "guardme/history").also { EmergencyHistory.attach(this, it) }
        MethodChannel(messenger, "guardme/location_clock").setMethodCallHandler { call, result ->
            if (call.method != "sample") result.notImplemented()
            else result.success(mapOf(
                "wall" to System.currentTimeMillis(),
                "elapsed" to SystemClock.elapsedRealtime(),
                "boot" to android.provider.Settings.Global.getInt(
                    contentResolver, android.provider.Settings.Global.BOOT_COUNT, -1)
            ))
        }
        MethodChannel(messenger, "guardme/emergency_sms").setMethodCallHandler(sms::handle)
    }
}

class LockedTileConfirmation : TileConfirmation()

open class TileConfirmation : SosHost() {
    private var valid = false
    private var minimum = 3000L
    private var started: Long? = null
    private var bound: String? = null
    private var aboveLock = false
    private var ready: MethodChannel.Result? = null
    private val startWhenFocused = Runnable {
        val reply = ready ?: return@Runnable
        if (!visible()) return@Runnable
        ready = null
        started = SystemClock.elapsedRealtime()
        Tap.record("presentation accepted")
        reply.success(true)
    }
    private val handler = Handler(Looper.getMainLooper())

    override fun getDartEntrypointFunctionName() =
        if (this is WidgetConfirmation) "widgetMain" else "tileMain"
    override fun shouldHandleDeeplinking() = false

    @Suppress("DEPRECATION")
    override fun onCreate(savedInstanceState: Bundle?) {
        val tap = intent.getStringExtra("tap")
        val direct = this is LockedTileConfirmation
        valid = if (this is WidgetConfirmation) {
            acceptsTap(savedInstanceState != null) && !sosBlocked()
        } else savedInstanceState == null && !Tap.active &&
            Tap.request.consume(tap, direct, locked, optedIn, SystemClock.elapsedRealtime())
        Tap.record("${javaClass.simpleName} created valid=$valid locked=$locked restored=${savedInstanceState != null}")
        aboveLock = valid && direct
        if (valid) {
            Tap.active = true
        }
        window.addFlags(LayoutParams.FLAG_SECURE)
        if (aboveLock) {
            if (Build.VERSION.SDK_INT >= 27) setShowWhenLocked(true)
            else window.addFlags(LayoutParams.FLAG_SHOW_WHEN_LOCKED)
        }
        super.onCreate(savedInstanceState)
        if (!valid && this is WidgetConfirmation) {
            // A competing alert or cooldown already produced its own feedback.
            if (!acceptsTap(savedInstanceState != null)) notice()
            finishAndRemoveTask()
            return
        }
        if (!valid || (locked && !aboveLock)) return abort()
        handler.postDelayed({ if (started == null) abort() }, 12000)
    }

    private fun visible() = valid && !isFinishing && foreground && hasWindowFocus() &&
        window.decorView.isShown && getSystemService(PowerManager::class.java)!!.isInteractive &&
        (!locked || (aboveLock && optedIn))

    private fun abort() {
        Tap.record("abort foreground=$foreground focus=${hasWindowFocus()}")
        if (!isFinishing) {
            notice()
            finishAndRemoveTask()
        }
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        Tap.record("focus=$hasFocus")
        handler.removeCallbacks(startWhenFocused)
        if (hasFocus && ready != null) handler.postDelayed(startWhenFocused, 300)
        if (!hasFocus && started != null) finishAndRemoveTask()
    }

    override fun onPause() {
        Tap.record("pause finishing=$isFinishing")
        if (!isFinishing) finishAndRemoveTask()
        super.onPause()
    }

    override fun onDestroy() {
        Tap.record("destroy")
        handler.removeCallbacksAndMessages(null)
        if (valid) Tap.active = false
        valid = false
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "guardme/tile")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "begin" -> {
                        Tap.record("frame visible=${visible()}")
                        if (!valid || started != null || ready != null) result.success(false)
                        else {
                            minimum = countdownMs(call.arguments)
                            ready = result
                            handler.postDelayed(startWhenFocused, 300)
                        }
                    }
                    "close" -> {
                        Tap.record(if (call.arguments == true) "cancel" else "close")
                        result.success(null)
                        finishAndRemoveTask()
                    }
                    else -> result.notImplemented()
                }
            }
    }

    fun canSubmit(event: String): Boolean {
        val start = started ?: return false
        if (this is WidgetConfirmation && !acceptsTap(false)) return false
        if (!visible() || SystemClock.elapsedRealtime() - start !in minimum..(minimum + 27000L)) return false
        if (bound == null) bound = event
        return bound == event
    }
}
