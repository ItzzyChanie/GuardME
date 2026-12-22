package com.example.guardme

import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.SystemClock
import android.telephony.SmsManager
import android.telephony.SmsMessage
import java.util.UUID

// Only the main looper accesses the registry. Neither bodies nor destinations are retained.
internal val attempts = mutableMapOf<String, SmsAttempt>()

private val resultNames by lazy {
    SmsManager::class.java.fields.filter {
        it.name.startsWith("RESULT_") && it.type == Int::class.javaPrimitiveType
    }.associate { it.getInt(null) to it.name }
}

internal class SmsPart {
    private var sent: Map<String, Any?>? = null
    private var delivery: Map<String, Any?>? = null
    private var state = "waiting"
    private var confirmed = false
    private var finalReport = false

    fun record(kind: String, code: Int, radio: Int?, report: Int?, elapsed: Long) {
        val info = mapOf(
            "code" to code, "name" to if (code == Activity.RESULT_OK) "RESULT_OK"
                else resultNames[code] ?: "UNKNOWN_RESULT",
            "errorCode" to radio, "timestamp" to System.currentTimeMillis(),
            "elapsed" to elapsed, "tpStatus" to report
        )
        if (kind == "sent" && sent == null) {
            sent = info
            state = when (code) {
                Activity.RESULT_OK -> "sent"
                SmsManager.RESULT_ERROR_RADIO_OFF -> "radio"
                SmsManager.RESULT_ERROR_NO_SERVICE -> "service"
                else -> "failed"
            }
        } else if (kind == "delivery" && !finalReport) {
            if (delivery != null && (report == null || delivery?.get("tpStatus") == report)) return
            delivery = info
            confirmed = report == 0
            finalReport = report != null && (confirmed || report in 1..31 || report in 64..127)
        }
    }

    fun snapshot(index: Int) = mapOf(
        "index" to index, "sent" to sent, "delivery" to delivery,
        "status" to if (state == "sent" && confirmed) "delivered" else state
    )
}

internal class SmsAttempt(
    private val event: String, private val recipient: String,
    private val sub: Int, val count: Int, private val encoding: String, private val units: Int,
    private val slot: Int = 0
) {
    val key = UUID.randomUUID().toString()
    val start = SystemClock.elapsedRealtime()
    val parts = List(count) { SmsPart() }
    private val tokens = mutableListOf<PendingIntent>()

    fun callbacks(context: Context, kind: String) = ArrayList(parts.indices.map { index ->
        // Explicit non-exported target and fixed random URI. Android fills radio extras / PDU.
        val intent = Intent(context, SmsReceipt::class.java)
            .setAction("com.example.guardme.SMS_RECEIPT")
            .setData(Uri.parse("guardme://sms/$key/$index/$kind/$event/$slot"))
        val mutable = if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0
        val once = if (kind == "sent") PendingIntent.FLAG_ONE_SHOT else 0
        PendingIntent.getBroadcast(context, 0, intent, mutable or once).also { tokens.add(it) }
    })

    fun clear() {
        attempts.remove(key)
        tokens.forEach { it.cancel() }
        tokens.clear()
    }

    fun metadata() = mapOf("event" to event, "recipient" to recipient, "key" to key,
        "sub" to sub, "parts" to count, "encoding" to encoding, "units" to units)
}

class SmsReceipt : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val uri = intent.data ?: return
        val path = uri.pathSegments
        if (uri.scheme != "guardme" || uri.host != "sms" || path.size !in listOf(3, 5)) return
        val attempt = attempts[path[0]]
        val part = attempt?.parts?.getOrNull(path[1].toIntOrNull() ?: return)
        val report = if (path[2] == "delivery") runCatching {
            val pdu = intent.getByteArrayExtra("pdu")
            if (pdu != null && intent.getStringExtra("format") == "3gpp")
                SmsMessage.createFromPdu(pdu, "3gpp")?.takeIf { it.isStatusReportMessage }?.status
            else null
        }.getOrNull() else null
        val radio = if (intent.hasExtra("errorCode")) intent.getIntExtra("errorCode", -1) else null
        val code = resultCode
        if (path.size == 5 && path[1] == "0" && path[3] != "probe") {
            val pending = goAsync()
            EmergencyHistory.receipt(context.applicationContext, path[3], path[4], path[2],
                if (path[2] == "sent") code else report) { pending.finish() }
        }
        if (attempt == null || part == null) return
        part.record(path[2], code, radio, report, SystemClock.elapsedRealtime() - attempt.start)
    }
}

internal fun unitsOf(body: String) = SmsMessage.calculateLength(body, false)[1]

internal fun encodingOf(body: String) = when (SmsMessage.calculateLength(body, false)[3]) {
    SmsMessage.ENCODING_7BIT -> "7-bit"
    SmsMessage.ENCODING_16BIT -> "16-bit"
    else -> "other"
}

internal fun splitSms(manager: SmsManager, body: String): ArrayList<String> {
    val parts = manager.divideMessage(body)
    require(parts.isNotEmpty() && parts.joinToString("") == body)
    return parts
}

internal fun <T> routeSms(count: Int, sent: List<T>, delivery: List<T>,
                          single: () -> Unit, multi: () -> Unit) {
    require(count > 0 && sent.size == count && delivery.size == count)
    if (count == 1) single() else multi()
}

internal fun validProductionSms(body: String): Boolean {
    val opening = "GUARDME SOS! I might in danger right now. Need help. Contact me now."
    if (!body.startsWith("$opening\nGPS: ")) return false
    // Restrict the wire format to the formatter's plain text alphabet.
    if (!Regex("""[A-Za-z0-9 !.,:+\n-]+""").matches(body) ||
        Regex("""[A-Za-z]\.[A-Za-z]""").containsMatchIn(body)) return false
    val gps = body.lines()[1]
    if (gps == "GPS: Location unavailable.") return true
    val match = Regex("""GPS: Latitude: (-?[0-9]{1,2}\.[0-9]{6}), Longitude: (-?[0-9]{1,3}\.[0-9]{6})""")
        .matchEntire(gps) ?: return false
    return match.groupValues[1].toDouble() in -90.0..90.0 &&
        match.groupValues[2].toDouble() in -180.0..180.0
}

internal fun validProfileD(body: String): Boolean {
    val unavailable = Regex(
        """GUARDME TEST - NO EMERGENCY\.\nGPS: Location unavailable\.\n""" +
        """[0-9]{1,2} [A-Z][a-z]{2} [0-9]{2}:[0-9]{2} (?:PHT|UTC[+-][0-9]{2}:[0-9]{2})\."""
    )
    if (unavailable.matches(body)) return true
    val pattern = Regex(
        """GUARDME TEST - NO EMERGENCY\.\nGPS: Latitude: (-?[0-9]{1,2}\.[0-9]{6}), Longitude: (-?[0-9]{1,3}\.[0-9]{6})\n""" +
        """(?:(?:Fresh|Approx\.) fix: [0-9]{1,4}m accuracy\.|Last known: [0-9]{1,3}s ago\. (?:Approx\. )?Accuracy: [0-9]{1,4}m\.)\n""" +
        """[0-9]{1,2} [A-Z][a-z]{2} [0-9]{2}:[0-9]{2} (?:PHT|UTC[+-][0-9]{2}:[0-9]{2})\."""
    )
    val match = pattern.matchEntire(body) ?: return false
    return match.groupValues[1].toDouble() in -90.0..90.0 &&
        match.groupValues[2].toDouble() in -180.0..180.0
}

// Debug-only checks on the actual modem configuration. No destination or send API.
internal fun probeSms(context: Context, manager: SmsManager, samples: List<String>): List<String> {
    require(samples.size == 5 && samples.all { it.length in 1..512 })
    check(smsWaitMs(null, "first", 0) == 0L)
    check(smsWaitMs("one", "two", 0) == 30000L)
    check(smsWaitMs("one", "one", 1) == 0L)
    check(smsWaitMs("one", "two", 29999) == 1L)
    check(smsWaitMs("one", "two", 30000) == 0L)
    check(validProfileD(samples[1]))
    check(validProfileD(samples[2]))
    check(validProductionSms(samples[3]))
    check(!validProductionSms(samples[1]))
    val summary = samples.map { body ->
        val parts = splitSms(manager, body)
        val attempt = SmsAttempt("probe", "synthetic", -1, parts.size, encodingOf(body), unitsOf(body))
        try {
            val sent = attempt.callbacks(context, "sent")
            val delivery = attempt.callbacks(context, "delivery")
            check((sent + delivery).toSet().size == 2 * parts.size)
            routeSms(parts.size, sent, delivery, { check(parts.size == 1) }, { check(parts.size > 1) })
            "${encodingOf(body)} / ${parts.size}"
        } finally {
            attempt.clear()
        }
    }
    check(summary[0] == "7-bit / 1" && summary[1] == "7-bit / 1")
    check(summary[2] == "7-bit / 1")
    check(summary[3].startsWith("7-bit"))
    check(summary[4] == "16-bit / 2")
    val part = SmsPart()
    check(part.snapshot(0)["status"] == "waiting")
    part.record("delivery", -1, null, 0, 5)
    part.record("sent", -1, null, null, 8)
    part.record("sent", 1, 99, null, 9)
    check(part.snapshot(0)["status"] == "delivered")
    val failure = SmsPart()
    failure.record("sent", 1, 99, null, 10)
    val result = failure.snapshot(1)
    check(result["status"] == "failed" && (result["sent"] as Map<*, *>)["errorCode"] == 99)
    return summary.mapIndexed { i, result -> "$result / ${unitsOf(samples[i])} units" }
}
