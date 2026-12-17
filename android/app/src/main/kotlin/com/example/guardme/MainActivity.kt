package com.example.guardme

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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
