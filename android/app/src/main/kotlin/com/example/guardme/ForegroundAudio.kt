package com.example.guardme

import android.Manifest
import android.annotation.SuppressLint
import android.content.pm.PackageManager
import android.media.AudioFormat
import android.media.AudioManager
import android.media.audiofx.AudioEffect
import android.media.audiofx.AutomaticGainControl
import android.media.audiofx.AcousticEchoCanceler
import android.media.audiofx.NoiseSuppressor
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Build
import android.os.Looper
import android.view.ViewTreeObserver
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver

/**
 * Caller owns the library and closes it on a worker after busy clears.
 * One explicit enrollment attempt or controlled foreground test. Call start() on the resumed activity's main thread
 * after permission is granted. Close on the main thread. No automatic start or resume.
 */
internal class ForegroundAudio private constructor(
    private val host: MainActivity,
    private val once: Boolean,
    signal: (() -> Unit)?,
    recognize: (ByteArray, () -> Boolean) -> AcousticKeyword.Verdict
) : AutoCloseable {
    constructor(host: MainActivity, capture: (ByteArray, () -> Boolean) -> AcousticKeyword.Verdict) :
        this(host, true, null, capture)

    constructor(host: MainActivity, draft: EnrollmentDraft) :
        this(host, true, null, { pcm, stop -> draft.evaluate(pcm, stop).asVerdict() })

    constructor(host: MainActivity, bank: TemplateLibrary, signal: () -> Unit) :
        this(host, false, signal, { pcm, stop -> matchSegment(pcm, bank, stop) })

    var checkRoutes = false
    @Volatile var routeSummary = ""
        private set

    // Report effect types, never session IDs, device names, levels or audio.
    private fun route(record: AudioRecord): String {
        if (Build.VERSION.SDK_INT < 29) return "requested=${record.audioSource}"
        val current = record.activeRecordingConfiguration ?: return "noConfig"
        fun effects(list: List<AudioEffect.Descriptor>) = list.joinToString(",") {
            when (it.type) {
                AudioEffect.EFFECT_TYPE_NS -> "NS"
                AudioEffect.EFFECT_TYPE_AGC -> "AGC"
                AudioEffect.EFFECT_TYPE_AEC -> "AEC"
                else -> "other"
            }
        }.ifEmpty { "none" }
        return "${current.clientAudioSource}/${current.audioSource}:${current.format.sampleRate}:" +
            "${effects(current.clientEffects)}/${effects(current.effects)}:silenced=${current.isClientSilenced}"
    }

    // One-shot hardware comparison for an explicitly started foreground test.
    // No read(), recognition, effect changes or persistence on the comparison routes.
    @SuppressLint("MissingPermission")
    private fun compareRoutes(size: Int) {
        val manager = host.getSystemService(AudioManager::class.java) ?: return
        val raw = manager.getProperty(AudioManager.PROPERTY_SUPPORT_AUDIO_SOURCE_UNPROCESSED) == "true"
        val sources = listOf(MediaRecorder.AudioSource.MIC, MediaRecorder.AudioSource.VOICE_RECOGNITION,
            MediaRecorder.AudioSource.VOICE_COMMUNICATION, MediaRecorder.AudioSource.UNPROCESSED)
        routeSummary = "raw=$raw"
        for (source in sources) {
            if (state != AudioSession.State.OPENING) return
            if (!raw && source == MediaRecorder.AudioSource.UNPROCESSED) continue
            val summary = try {
                val r = AudioRecord(source, 16000, AudioFormat.CHANNEL_IN_MONO,
                    AudioFormat.ENCODING_PCM_16BIT, size)
                try {
                    if (state != AudioSession.State.OPENING) return
                    r.startRecording()
                    Thread.sleep(90)
                    if (r.recordingState == AudioRecord.RECORDSTATE_RECORDING) route(r) else "failed"
                } finally {
                    runCatching { r.stop() }
                    r.release()
                }
            } catch (_: RuntimeException) { "unsupported" }
            routeSummary += " source$source=$summary"
        }
    }

    @Volatile var suppression = false
        private set
    private val session = AudioSession({ Recorder() }, {
        host.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
    }, recognize).apply {
        singleTake = once
        monitorSignal = signal
    }
    val consumed get() = session.consumed
    val processing get() = session.processing
    private val lifecycle = LifecycleEventObserver { _, event ->
        if (event == Lifecycle.Event.ON_PAUSE || event == Lifecycle.Event.ON_DESTROY) interrupt()
    }
    private val focus = ViewTreeObserver.OnWindowFocusChangeListener { if (!it) interrupt() }
    private var observer: ViewTreeObserver? = null
    val state get() = session.state
    val busy get() = session.busy
    val droppedSegments get() = session.droppedSegments
    val initializationNs get() = session.initializationNs
    fun poll() = session.poll()

    fun start(): Boolean {
        check(Looper.myLooper() == Looper.getMainLooper())
        if (busy || !host.hasWindowFocus() ||
            host.lifecycle.currentState != Lifecycle.State.RESUMED ||
            !host.packageManager.hasSystemFeature(PackageManager.FEATURE_MICROPHONE)) return false
        detach()
        if (!session.start()) return false
        host.lifecycle.addObserver(lifecycle)
        observer = host.window.decorView.viewTreeObserver.also {
            it.addOnWindowFocusChangeListener(focus)
        }
        return true
    }

    private fun detach() {
        host.lifecycle.removeObserver(lifecycle)
        observer?.takeIf { it.isAlive }?.removeOnWindowFocusChangeListener(focus)
        observer = null
    }

    var interrupted = false
        private set

    private fun interrupt() {
        interrupted = true
        session.stop(AudioSession.State.INTERRUPTED)
        detach()
    }

    override fun close() {
        check(Looper.myLooper() == Looper.getMainLooper())
        session.stop()
        detach()
    }

    private inner class Recorder : AudioSession.Input {
        private var effect: android.media.audiofx.NoiseSuppressor? = null
        private var checked = false
        private var input: AudioRecord? = null

        @SuppressLint("MissingPermission")
        override fun open() {
            val rate = SpeechStream.RATE
            val mono = AudioFormat.CHANNEL_IN_MONO
            val encoding = AudioFormat.ENCODING_PCM_16BIT
            val minimum = AudioRecord.getMinBufferSize(rate, mono, encoding)
            check(minimum in 1..(rate * 2))
            if (!once && checkRoutes) {
                runCatching { compareRoutes(maxOf(minimum, rate)) }
                check(state == AudioSession.State.OPENING)
            }
            val record = AudioRecord(MediaRecorder.AudioSource.MIC, rate, mono, encoding,
                maxOf(minimum, rate))
            input = record
            check(record.state == AudioRecord.STATE_INITIALIZED && record.sampleRate == rate &&
                record.channelCount == 1 && record.audioFormat == encoding)
            // Use the device's session-local effect if supported. Never attach to enrollment.
            if (!once) {
                try {
                    if (android.media.audiofx.NoiseSuppressor.isAvailable()) {
                        effect = android.media.audiofx.NoiseSuppressor.create(record.audioSessionId)
                        effect?.setEnabled(true)
                        suppression = effect?.enabled == true
                    }
                } catch (_: RuntimeException) {
                    suppression = false
                }
            }
            record.startRecording()
            check(record.recordingState == AudioRecord.RECORDSTATE_RECORDING)
        }

        override fun read(dst: ShortArray): Int {
            val record = checkNotNull(input)
            if (!once && !checked && consumed >= SpeechStream.FRAME * 10) {
                checked = true
                routeSummary += runCatching {
                    " availableNS=${NoiseSuppressor.isAvailable()} AGC=${AutomaticGainControl.isAvailable()}" +
                        " AEC=${AcousticEchoCanceler.isAvailable()} active=${route(record)}"
                }.getOrDefault(" unavailable")
            }
            if (Build.VERSION.SDK_INT >= 29 &&
                record.activeRecordingConfiguration?.isClientSilenced == true) return AudioSession.SILENCED
            if (record.recordingState != AudioRecord.RECORDSTATE_RECORDING) return AudioSession.LOST
            val count = record.read(dst, 0, dst.size, AudioRecord.READ_NON_BLOCKING)
            return when {
                count == AudioRecord.ERROR_DEAD_OBJECT -> AudioSession.LOST
                count < 0 -> error("Audio read failed")
                else -> count
            }
        }

        override fun close() {
            val record = input ?: return
            input = null
            runCatching { effect?.release() }
            effect = null
            suppression = false
            try {
                if (record.recordingState == AudioRecord.RECORDSTATE_RECORDING) record.stop()
            } finally { record.release() }
        }
    }
}
