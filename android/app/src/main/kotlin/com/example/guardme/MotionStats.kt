package com.example.guardme

import java.util.ArrayDeque
import kotlin.math.max
import kotlin.math.min

// Times are in elapsedRealtimeNanos, except uptime and wall clock labels (ms).
class MotionStats {
    private val history = ArrayDeque<String>()
    var id = 0L
    var total = 0L
    var magnitude = 0.0
    var callback = 0L
    var gaps = 0
    var stalls = 0
    private var first = 0L
    private var last = 0L
    private var maxInterval = 0L
    private var maxDelay = 0L
    private var invalid = 0
    private var start = 0L
    private var uptime = 0L
    private var count = 0
    private var low = Double.MAX_VALUE
    private var high = 0.0
    private var sum = 0.0
    private var delay = 0L
    private var interval = 0L
    private var delivery = 0L
    private var sampleStart = 0L
    private var receiptStart = 0L
    private var previousUptime = 0L
    private var stale = 0
    private var maxPause = 0L
    private var maxSleepMs = 0L
    private var lastScreenOff: ScreenInterval? = null

    // One bounded, callback-based summary. Reading isHeld only on transitions
    // and stalls avoids adding a timer or creating a second source of wakeups.
    private class ScreenInterval(val start: Long, val uptime: Long, val initial: Long,
                                 val initialGaps: Int, val initialStalls: Int,
                                 val held: Boolean) {
        var maxDelay = 0L
        var maxPause = 0L
        var maxSampleGap = 0L
        var stale = 0
        var pausesWhileHeld = 0
        var maxSuspend = 0L
        var firstReceipt = 0L
    }

    fun screenOff(now: Long, up: Long, held: Boolean) {
        lastScreenOff = ScreenInterval(now, up, total, gaps, stalls, held)
    }

    fun screenOn(now: Long, up: Long, held: Boolean) {
        val s = lastScreenOff ?: return
        val duration = now - s.start
        val n = total - s.initial
        val first = if (n == 0L) now else s.firstReceipt
        val lastReceipt = if (n == 0L) s.start else callback
        val edge = max(first - s.start, now - lastReceipt)
        remember("standby id=$id startNs=${s.start} endNs=$now durationMs=${duration/1000000} " +
            "sleepMs=${max(0L,duration/1000000-(up-s.uptime))} startCount=${s.initial} endCount=$total " +
            "callbacks=$n firstReceiptNs=${s.firstReceipt} lastReceiptNs=$lastReceipt " +
            "maxEdgeSilenceNs=$edge maxInternalPauseNs=${s.maxPause} maxDeliveryNs=${s.maxDelay} " +
            "maxSampleGapNs=${s.maxSampleGap} stale150ms=${s.stale} gaps=${gaps-s.initialGaps} " +
            "stalls=${stalls-s.initialStalls} maxSuspendMs=${s.maxSuspend} " +
            "heldAtStart=${s.held} heldAtEnd=$held stallsWhileHeld=${s.pausesWhileHeld}")
        lastScreenOff = null
    }

    private fun remember(line: String) {
        if (history.size >= 600) history.removeFirst()
        history.addLast(line)
    }

    fun mark(label: String, now: Long, up: Long) {
        flush(now, up)
        remember("wallMs=${System.currentTimeMillis()} elapsedNs=$now id=$id n=$total $label")
    }

    fun begin(now: Long, up: Long) {
        flush(now, up)
        id = now
        first = 0
        last = 0
        callback = 0
        total = 0
        magnitude = 0.0
        gaps = 0
        stalls = 0
        invalid = 0
        maxInterval = 0
        maxDelay = 0
        previousUptime = 0
        stale = 0
        maxPause = 0
        maxSleepMs = 0
        lastScreenOff = null
        mark("registered", now, up)
    }

    fun sample(t: Long, r: Long, up: Long, value: Double, held: Boolean = false) {
        if (r - start >= 5_000_000_000L) flush(r, up)
        if (count == 0) {
            sampleStart = t
            receiptStart = r
        }
        if (t <= last || t > r) invalid++
        val screen = lastScreenOff
        if (r-t > 150_000_000L) stale++
        if (screen != null) {
            if (r-t > 150_000_000L) screen.stale++
            screen.maxDelay = max(screen.maxDelay, r-t)
            if (screen.firstReceipt == 0L) screen.firstReceipt = r
        }
        if (total == 0L) first = t else {
            val dt = t - last
            val dr = r - callback
            val sleep = max(0L, dr/1000000 - (up-previousUptime))
            maxSleepMs = max(maxSleepMs, sleep)
            maxPause = max(maxPause, dr)
            if (screen != null) {
                if (dr > 250_000_000L && held) screen.pausesWhileHeld++
                if (callback >= screen.start) {
                    screen.maxPause = max(screen.maxPause, dr)
                    screen.maxSuspend = max(screen.maxSuspend, sleep)
                    screen.maxSampleGap = max(screen.maxSampleGap, dt)
                }
            }
            if (dt > 250_000_000L) gaps++
            if (dr > 250_000_000L) stalls++
            interval = max(interval, dt)
            delivery = max(delivery, dr)
            maxInterval = max(maxInterval, dt)
        }
        last = t
        callback = r
        previousUptime = up
        total++
        count++
        delay = max(delay, r - t)
        maxDelay = max(maxDelay, delay)
        magnitude = value
        sum += value
        low = min(low, value)
        high = max(high, value)
    }

    private fun window(now: Long, up: Long) =
        "windowNs=$start..$now sleepEstimateMs=${(now-start)/1000000-(up-uptime)} n=$count total=$total " +
        "eventNs=$sampleStart..$last receiptNs=$receiptStart..$callback " +
        "maxIntervalNs=$interval maxReceiptGapNs=$delivery maxDelayNs=$delay " +
        "magnitudeMinMeanMax=$low/${sum/count}/$high"

    private fun flush(now: Long, up: Long) {
        if (count > 0) remember(window(now, up))
        count = 0
        sum = 0.0
        low = Double.MAX_VALUE
        high = 0.0
        delay = 0
        interval = 0
        delivery = 0
        start = now
        uptime = up
    }

    val hz get() = if (last > first) (total-1)*1e9/(last-first) else 0.0

    fun dump(out: java.io.PrintWriter, now: Long, up: Long, summaryOnly: Boolean = false) {
        history.forEach { if (!summaryOnly || !it.startsWith("windowNs=")) out.println(it) }
        if (!summaryOnly && count > 0) out.println(window(now, up))
        out.println("id=$id total=$total hz=$hz avgIntervalNs=${if (total>1) (last-first)/(total-1) else 0} " +
            "maxIntervalNs=$maxInterval maxDelayNs=$maxDelay gaps=$gaps stalls=$stalls invalid=$invalid " +
            "lastEventNs=$last lastReceiptNs=$callback nowNs=$now magnitude=$magnitude " +
            "maxPauseNs=$maxPause maxSuspendMs=$maxSleepMs stale150ms=$stale")
    }
}
