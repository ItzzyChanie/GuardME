package com.example.guardme

import android.Manifest
import android.content.pm.PackageManager
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.PrintWriter
import java.util.concurrent.Executor

/** Explicit foreground sessions only. No background service, enrollment writes or dispatch API. */
internal class VoiceMonitor(
    private val host: MainActivity, messenger: BinaryMessenger, private val vault: VoiceVault,
    private val exclusions: Exclusions, private val worker: Executor, private val occupied: () -> Boolean
) {
    companion object { const val REQUEST = 7342 }
    private val channel = MethodChannel(messenger, "guardme/voiceTest")
    private val prefs = host.getSharedPreferences("guardian", 0)
    private val main = Handler(Looper.getMainLooper())
    private val gate = MonitorGate()
    private var configured = false
    private var test = false
    val testing get() = test && !destroyed
    private var destroyed = false
    private var audio: ForegroundAudio? = null
    private var bank: TemplateLibrary? = null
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

    private var compareUntil = 0L
    // An adb request alone never starts the microphone or changes monitoring preference.
    fun checkNextStart() {
        if (testing && !gate.enabled && allowed()) compareUntil = System.nanoTime() + 120_000_000_000L
    }

    private var sequence = 0L
    private var pending: Long? = null
    private var reserved: Long? = null
    private var resumeWanted = false
    private var recognized = 0L
    private var emitted = 0L
    private var endpointMs = 0L
    private var state = if (prefs.getBoolean("voiceTestWanted", false)) "paused" else "inactive"
    private var started = 0L
    private var listening = 0L
    private var events = 0
    private var matches = 0
    private var shown = 0
    // Bounded volatile test observations. No samples, feature values, labels or IDs.
    private val timings = java.util.ArrayDeque<String>()

    private fun allowed() = !destroyed && configured && host.voiceForeground && !occupied()
    private fun permitted() = host.checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
        PackageManager.PERMISSION_GRANTED

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "policy" -> {
                    val mode = call.arguments as? Boolean
                    if (mode == null || test != mode) pause()
                    configured = mode != null
                    test = mode == true
                }
                "claimVoice" -> {
                    val id = (call.arguments as? Number)?.toLong()
                    val ok = id != null && id == pending && gate.enabled && allowed() &&
                        permitted() && System.nanoTime() - recognized in 0..2_000_000_000L &&
                        !host.sosBlocked() && sosGate.reserve(this)
                    if (ok) {
                        reserved = id
                        suspendForSheet()
                    }
                    return@setMethodCallHandler result.success(ok)
                }
                "voiceVisible" -> {
                    val ok = reserved != null && reserved == call.argument<Number>("id")?.toLong() &&
                        test == call.argument<Boolean>("test") && sessionValid() &&
                        sosGate.begin(this, android.os.SystemClock.elapsedRealtime(), call.argument<Int>("seconds"))
                    if (ok) {
                        val now = System.nanoTime()
                        shown++
                        playCue()
                        note("sheet=$shown recognitionToSheetMs=${(now-recognized)/1000000} " +
                            "estimatedEndToSheetMs=${endpointMs+(now-emitted)/1000000}")
                    }
                    return@setMethodCallHandler result.success(ok)
                }
                "voiceOutcome" -> {
                    if (reserved != null) {
                        val outcome = call.argument<String>("state")
                        if (outcome != "countdown") stopCue()
                        if (outcome == "cancelled") sosGate.interrupt(this)
                        if (outcome in listOf("countdown", "cancelled", "simulated", "failed", "noContacts"))
                            note("voiceState=$outcome countdownMs=${call.argument<Number>("ms")}")
                    }
                }
                "suspendForSheet" -> suspendForSheet()
                "sheetClosed" -> {
                    if (reserved == (call.arguments as? Number)?.toLong()) {
                        stopCue()
                        sosGate.release(this)
                        reserved = null
                        val restart = resumeWanted && test
                        resumeWanted = false
                        if (restart && allowed() && permitted()) start(true)
                        else if (state == "sos") publish(if (test) "paused" else "inactive")
                    }
                }
                "start" -> if (reserved == null && call.arguments == test) start()
                "stop" -> {
                    prefs.edit().putBoolean("voiceTestWanted", false).apply()
                    resumeWanted = false
                    stop("inactive")
                }
                "pause" -> pause()
                "state" -> Unit
                else -> return@setMethodCallHandler result.notImplemented()
            }
            result.success(state)
        }
    }

    private fun publish(next: String) {
        if (state == next) return
        state = next
        if (!destroyed) channel.invokeMethod("state", next)
    }

    private fun start(resuming: Boolean = false) {
        val token = gate.begin(configured, allowed(), audio != null) ?: return
        if (!permitted()) {
            stop("permission")
            try { host.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), REQUEST) }
            catch (_: Exception) { publish("permission") }
            return
        }
        started = System.nanoTime()
        listening = 0L
        if (!resuming) {
            events = 0
            matches = 0
            shown = 0
            timings.clear()
        }
        publish("starting")
        worker.execute {
            val loaded = try { vault.personalBank(exclusions) } catch (_: Exception) { null }
            main.post {
                if (!gate.valid(token) || !allowed() || !permitted() || loaded == null) {
                    loaded?.let { worker.execute { it.close() } }
                    if (gate.valid(token)) stop(when {
                        loaded == null -> "setup"
                        !permitted() -> "permission"
                        else -> "paused"
                    })
                    return@post
                }
                bank = loaded
                val source = ForegroundAudio(host, loaded) { main.post { drain(token) } }
                source.checkRoutes = !resuming && compareUntil != 0L && System.nanoTime() < compareUntil
                compareUntil = 0L
                audio = source
                if (!source.start()) stop("unavailable")
                else prefs.edit().putBoolean("voiceTestWanted", test).apply()
            }
        }
    }

    private fun note(line: String) {
        if (timings.size == 32) timings.removeFirst()
        timings.addLast(line)
    }

    private fun drain(token: Long) {
        if (!gate.valid(token)) return
        val source = audio ?: return
        if (!allowed() || source.interrupted) return stop("paused")
        if (!permitted()) return stop("permission")
        if (!source.busy) return stop(when (source.state) {
            AudioSession.State.DENIED -> "permission"
            AudioSession.State.INTERRUPTED -> "paused"
            else -> "unavailable"
        })
        if (source.state != AudioSession.State.CAPTURING) return
        if (listening == 0L) {
            listening = System.nanoTime()
            note("routes ${source.routeSummary}")
            note("listeningMs=${(listening-started)/1000000} suppression=${source.suppression}")
        }
        publish("listening")
        val event = source.poll() ?: return
        val d = event.verdict.decision
        val index = ++events
        val detect = gate.accept(token, event)
        // This bank has just one positive family. Observe the old consensus on the
        // same segment without retaining distances or changing the delivery gate.
        val positive = if (d?.outcome == Outcome.NEGATIVE) d.competing else d?.distance
        val consensus = positive != null && positive <= AcousticKeyword.LIMIT
        val endpoint = (event.readySample - event.end) / 16 + 160
        val elapsed = (event.emittedNs - started) / 1000000
        note("segment=$index atMs=$elapsed spanMs=${(event.end-event.start)/16} " +
            "endpointMs=$endpoint processUs=${event.processingNs/1000} comparisons=${d?.comparisons} " +
            "outcome=${d?.outcome} consensus=$consensus clipped=${event.clipped > 0} capped=${event.limited} accepted=$detect")
        if (d?.outcome == Outcome.ERROR) return stop("unavailable")
        if (!detect) return
        matches++
        if (pending != null && System.nanoTime() - recognized < 2_000_000_000L) return
        recognized = System.nanoTime()
        emitted = event.emittedNs
        endpointMs = endpoint
        note("estimatedEndToRecognitionMs=${endpoint+(recognized-emitted)/1000000}")
        pending = ++sequence
        channel.invokeMethod("voiceCandidate", pending)
    }

    private fun sessionValid() = configured && !destroyed && resumeWanted &&
        state == "sos" && host.voicePresentation && permitted() && !occupied()

    fun permitsSms(id: Long, event: String): Boolean =
        sosGate.permitsVoice(this, reserved, id, test, sessionValid(), event, android.os.SystemClock.elapsedRealtime())

    private fun suspendForSheet() {
        resumeWanted = gate.enabled
        if (resumeWanted) stop("sos")
    }

    fun permissionResult() {
        if (state == "permission" && permitted()) publish("inactive")
    }

    fun pause() {
        sosGate.interrupt(this)
        stopCue()
        resumeWanted = false
        if (gate.enabled || state == "sos") stop("paused")
    }

    private fun stop(next: String) {
        gate.stop()
        audio?.close()
        audio = null
        pending = null
        bank?.let { worker.execute { it.close() } }
        bank = null
        publish(next)
    }

    fun dump(writer: PrintWriter) {
        val init = if (listening == 0L) -1 else (listening-started)/1000000
        writer.println("GMTest state=$state test=$test initMs=$init samples=${audio?.consumed ?: 0} " +
            "segments=$events matches=$matches shown=$shown drops=${audio?.droppedSegments ?: 0}")
        timings.forEach { writer.println("GMTest $it") }
    }

    fun destroy() {
        stopCue()
        destroyed = true
        sosGate.release(this)
        stop("paused")
        timings.clear()
        channel.setMethodCallHandler(null)
    }
}
