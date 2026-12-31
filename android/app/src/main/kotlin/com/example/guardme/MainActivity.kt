package com.example.guardme

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.SystemClock
import android.os.PowerManager
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : SosHost() {
    internal val voicePresentation get() = foreground && !locked && hasWindowFocus() &&
        window.decorView.isShown && getSystemService(PowerManager::class.java)!!.isInteractive
    internal val voiceForeground get() = voicePresentation &&
        sosGate.rejection(false, ShakeAlert.pending, 0L) == null
    internal fun permitsVoiceSms(id: Long, event: String) =
        voiceSetup?.monitor?.permitsSms(id, event) == true

    internal fun permitsImpactSms(id: Long, event: String) = falls?.permitsSms(id, event) == true

    private var falls: FallMonitor? = null
    private var voiceSetup: VoiceSetup? = null
    private var photoResult: MethodChannel.Result? = null

    @Deprecated("Android activity result bridge")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != 8310 && requestCode != 8311) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val result = photoResult ?: return
        photoResult = null
        if (resultCode != RESULT_OK) return result.success(null)
        Thread {
            try {
                val bitmap = if (requestCode == 8310) {
                    data?.extras?.get("data") as? android.graphics.Bitmap
                } else {
                    val uri = requireNotNull(data?.data)
                    require(uri.scheme == "content")
                    val opts = android.graphics.BitmapFactory.Options().apply { inJustDecodeBounds = true; inSampleSize = 1 }
                    contentResolver.openInputStream(uri)?.use { android.graphics.BitmapFactory.decodeStream(it, null, opts) }
                    require(opts.outWidth in 1..65536 && opts.outHeight in 1..65536)
                    while (maxOf(opts.outWidth, opts.outHeight) / opts.inSampleSize > 640) opts.inSampleSize *= 2
                    opts.inJustDecodeBounds = false
                    contentResolver.openInputStream(uri)?.use { android.graphics.BitmapFactory.decodeStream(it, null, opts) }
                }
                val bytes = java.io.ByteArrayOutputStream()
                check(requireNotNull(bitmap).compress(android.graphics.Bitmap.CompressFormat.JPEG, 84, bytes))
                runOnUiThread { result.success(bytes.toByteArray()) }
            } catch (_: Exception) {
                runOnUiThread { result.error("photo", "Cannot read image", null) }
            }
        }.start()
    }

    private val navigationSamples = java.util.ArrayDeque<String>()
    private val compass by lazy { NavigationCompass(this) }
    var shakeChannel: MethodChannel? = null
        private set

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        ShakeAlert.open(intent)
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        if (!hasFocus) {
            voiceSetup?.monitor?.pause()
            sosGate.interrupt(this)
        }
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) falls?.reconcile() else falls?.interrupt()
        if (hasFocus) ShakeAlert.deliver() else ShakeAlert.focusLost()
    }
    private val refreshIntent get() = Intent(this, LocationRefreshService::class.java)
    private var notificationResult: MethodChannel.Result? = null

    override fun onStart() {
        super.onStart()
        Guardian.init(this)
        Guardian.visibility(true)
    }

    override fun onStop() {
        compass.stop()
        Guardian.visibility(false)
        super.onStop()
    }

    override fun dump(prefix: String, fd: java.io.FileDescriptor?, writer: java.io.PrintWriter, args: Array<out String>?) {
        if (args?.contains("voiceTest") == true) {
            if (args.contains("checkNextStart")) voiceSetup?.monitor?.checkNextStart()
            voiceSetup?.monitor?.dump(writer)
        } else if (args?.contains("navigation") == true) {
            navigationSamples.forEach { writer.println("GMNav $it") }
            writer.println("GMNav " + compass.diagnostics())
        } else if (args?.contains("guardian") == true) {
            Guardian.dump(writer)
            Tap.dump(writer)
        }
        else super.dump(prefix, fd, writer, args)
    }

    override fun onDestroy() {
        falls?.destroy()
        falls = null
        voiceSetup?.destroy()
        voiceSetup = null
        compass.onCancel(null)
        sosGate.release(this)
        ShakeAlert.detach(this)
        shakeChannel = null
        stopService(refreshIntent)
        notificationResult?.success(false)
        notificationResult = null
        super.onDestroy()
    }

    override fun onResume() {
        super.onResume()
        falls?.reconcile()
        compass.start()
        ShakeAlert.deliver()
    }

    override fun onPause() {
        falls?.interrupt()
        voiceSetup?.monitor?.pause()
        sosGate.interrupt(this)
        ShakeAlert.focusLost()
        super.onPause()
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, grants: IntArray) {
        if (code == VoiceMonitor.REQUEST) { voiceSetup?.monitor?.permissionResult(); return }
        if (code == VoiceSetup.REQUEST) { voiceSetup?.permissionResult(); return }
        if (code == 7214 || code == 7215) {
            notificationResult?.success(if (code == 7215) GuardianService.allowed(this) else LocationRefreshService.allowed(this))
            notificationResult = null
            return
        }
        if (!sms.permissionResult(code)) super.onRequestPermissionsResult(code, permissions, grants)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        falls = FallMonitor(this, MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "guardme/fallTest"))
        voiceSetup = VoiceSetup(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "guardme/photo")
            .setMethodCallHandler { call, result ->
                if (photoResult != null) return@setMethodCallHandler result.error("busy", null, null)
                val camera = call.method == "camera"
                val intent = if (camera) Intent(android.provider.MediaStore.ACTION_IMAGE_CAPTURE)
                    else Intent(Intent.ACTION_GET_CONTENT).setType("image/*").addCategory(Intent.CATEGORY_OPENABLE)
                photoResult = result
                try {
                    startActivityForResult(intent, if (camera) 8310 else 8311)
                } catch (_: Exception) {
                    photoResult = null
                    result.error("unavailable", null, null)
                }
            }
        io.flutter.plugin.common.EventChannel(flutterEngine.dartExecutor.binaryMessenger,
            "guardme/navigation_compass").setStreamHandler(compass)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "guardme/navigation")
            .setMethodCallHandler { call, result ->
                if (call.method == "timing") {
                    val sample = call.arguments as? String
                    if (sample != null && sample.length <= 160 &&
                        sample.matches(Regex("(directions|transient|preview|tracking) (walking|driving|motorcycle)( [a-zA-Z]+=(-?[0-9]+|true|false))+"))) {
                        if (navigationSamples.size >= 32) navigationSamples.removeFirst()
                        navigationSamples.addLast(sample)
                    }
                    result.success(null)
                } else if (call.method != "online") result.notImplemented()
                else result.success(runCatching {
                    val network = getSystemService(android.net.ConnectivityManager::class.java)
                    network.getNetworkCapabilities(network.activeNetwork)
                        ?.hasCapability(android.net.NetworkCapabilities.NET_CAPABILITY_VALIDATED) == true
                }.getOrNull())
            }
        Guardian.init(this)
        ShakeAlert.attach(this)
        ShakeAlert.open(intent)
        shakeChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "guardme/shake")
        shakeChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "policy" -> {
                    val trial = call.argument<Boolean>("supervised") == true
                    Guardian.trialMode(trial)
                    ShakeAlert.policy(call.argument<Boolean>("armed") == true, call.argument<Int>("seconds"))
                    result.success(true)
                }
                "reserveManual" -> result.success(foreground && hasWindowFocus() &&
                    !locked && !sosBlocked() && sosGate.reserve(this))
                "beginManual" -> {
                    val ready = foreground && hasWindowFocus() && !locked && window.decorView.isShown &&
                        getSystemService(PowerManager::class.java)!!.isInteractive &&
                        sosGate.begin(this, SystemClock.elapsedRealtime(), call.arguments)
                    if (ready) Tap.record("manual countdown")
                    result.success(ready)
                }
                "endManual" -> {
                    sosGate.release(this)
                    result.success(null)
                }
                "begin" -> result.success(ShakeAlert.begin(call.arguments))
                "finish" -> {
                    ShakeAlert.finish(if (call.arguments == true) "cancelled" else "closed")
                    result.success(true)
                }
                "outcome" -> {
                    val state = call.argument<String>("state")
                    if (state != null && state.matches(Regex("[A-Za-z]+"))) {
                        ShakeAlert.record("SOS state=$state countdownMs=${call.argument<Int>("ms")}")
                    }
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "guardme/motion")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "batterySettings" -> return@setMethodCallHandler result.success(runCatching {
                        startActivity(Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                            Uri.fromParts("package", packageName, null)))
                        true
                    }.getOrDefault(false))
                    "notificationPermission" -> {
                        if (foreground && android.os.Build.VERSION.SDK_INT >= 33 && notificationResult == null &&
                            checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) != android.content.pm.PackageManager.PERMISSION_GRANTED) {
                            notificationResult = result
                            runCatching { requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 7215) }
                                .onFailure { notificationResult = null; result.success(false) }
                        } else result.success(GuardianService.allowed(this))
                        return@setMethodCallHandler
                    }
                    "fall" -> falls?.toggle(call.arguments == true, false)
                    "confirmLiveFall" -> falls?.toggle(call.arguments == true, true)
                    "motion", "background" -> Guardian.configure(call.method, call.arguments == true)
                    "sensitivity" -> Guardian.sensitivity(call.arguments as? String ?: "")
                    "state" -> Unit
                    else -> return@setMethodCallHandler result.notImplemented()
                }
                result.success(Guardian.state() + (falls?.state() ?: emptyMap()))
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "guardme/refresh")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "permission" -> {
                            if (foreground && android.os.Build.VERSION.SDK_INT >= 33 &&
                                notificationResult == null && checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) !=
                                android.content.pm.PackageManager.PERMISSION_GRANTED) {
                                notificationResult = result
                                requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 7214)
                            } else result.success(LocationRefreshService.allowed(this))
                        }
                        "start" -> {
                            if (!foreground || !LocationRefreshService.allowed(this)) result.success(false)
                            else {
                                if (android.os.Build.VERSION.SDK_INT >= 26) startForegroundService(refreshIntent)
                                else startService(refreshIntent)
                                result.success(true)
                            }
                        }
                        "active" -> result.success(LocationRefreshService.running && LocationRefreshService.allowed(this))
                        "stop" -> result.success(stopService(refreshIntent))
                        else -> result.notImplemented()
                    }
                } catch (_: Exception) {
                    if (call.method == "permission") notificationResult = null
                    result.success(false)
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "guardme/tile")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pinWidget" -> result.success(foreground && hasWindowFocus() && !locked &&
                        SosWidget.pin(this))
                    "allowed" -> result.success(lockAllowed)
                    "allow" -> result.success(foreground && hasWindowFocus() && !locked &&
                        tilePrefs.edit().putBoolean("allow", call.arguments == true).commit())
                    else -> result.notImplemented()
                }
            }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "guardme/communication",
        ).setMethodCallHandler { call, result ->
            val phone = call.argument<String>("phone")
            if (phone != null && !phone.matches(Regex("\\+?[0-9]{3,15}"))) {
                result.error("invalid_phone", "Invalid phone number", null)
                return@setMethodCallHandler
            }

            val intent = when (call.method) {
                "sms" -> {
                    if (phone == null) {
                        result.error("missing_phone", "A recipient is required", null)
                        return@setMethodCallHandler
                    }
                    Intent(Intent.ACTION_SENDTO, Uri.fromParts("smsto", phone, null))
                        .putExtra("sms_body", call.argument<String>("body"))
                }
                "dial" -> Intent(Intent.ACTION_DIAL).apply {
                    if (phone != null) data = Uri.fromParts("tel", phone, null)
                }
                else -> {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
            }
            try {
                startActivity(intent)
                result.success(true)
            } catch (_: ActivityNotFoundException) {
                result.success(false)
            } catch (_: SecurityException) {
                result.success(false)
            }
        }
    }
}
