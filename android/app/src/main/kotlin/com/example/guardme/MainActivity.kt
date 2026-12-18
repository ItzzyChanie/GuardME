package com.example.guardme

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val sms by lazy { EmergencySms(this) }
    private val refreshIntent get() = Intent(this, LocationRefreshService::class.java)
    private var notificationResult: MethodChannel.Result? = null

    override fun onDestroy() {
        stopService(refreshIntent)
        notificationResult?.success(false)
        notificationResult = null
        super.onDestroy()
    }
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

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, grants: IntArray) {
        if (code == 7214) {
            notificationResult?.success(LocationRefreshService.allowed(this))
            notificationResult = null
            return
        }
        if (!sms.permissionResult(code)) super.onRequestPermissionsResult(code, permissions, grants)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "guardme/location_clock")
            .setMethodCallHandler { call, result ->
                if (call.method != "sample") result.notImplemented()
                else result.success(mapOf(
                    "wall" to System.currentTimeMillis(),
                    "elapsed" to android.os.SystemClock.elapsedRealtime(),
                    "boot" to android.provider.Settings.Global.getInt(
                        contentResolver, android.provider.Settings.Global.BOOT_COUNT, -1)
                ))
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "guardme/emergency_sms")
            .setMethodCallHandler(sms::handle)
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
