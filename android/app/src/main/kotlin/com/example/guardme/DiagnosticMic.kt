package com.example.guardme

import android.Manifest
import android.annotation.SuppressLint
import android.content.pm.PackageManager
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Build
import android.os.SystemClock
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.abs
import kotlin.math.sqrt

/** One explicitly requested foreground take. No service, file or automatic retry. */
internal class DiagnosticMic(private val host: MainActivity, messenger: BinaryMessenger) {
    companion object {
        const val REQUEST = 7347
        private const val RATE = 16000
        private val capturing = java.util.concurrent.atomic.AtomicBoolean()
        private const val LIMIT = RATE * 12
    }

    private val channel = MethodChannel(messenger, "guardme/diagnosticMic")
    private var permission: MethodChannel.Result? = null
    private var take: Take? = null
    private val granted get() = host.checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
        PackageManager.PERMISSION_GRANTED
    private val available get() = host.packageManager.hasSystemFeature(PackageManager.FEATURE_MICROPHONE)
    private val raw get() = host.getSystemService(AudioManager::class.java)
        ?.getProperty(AudioManager.PROPERTY_SUPPORT_AUDIO_SOURCE_UNPROCESSED) == "true"

    init { channel.setMethodCallHandler(::handle) }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "info" -> result.success(mapOf("granted" to granted, "available" to available, "raw" to raw))
            "permission" -> {
                if (!available) return result.error("unavailable", null, null)
                if (permission != null) return result.error("busy", null, null)
                if (granted) return result.success(true)
                permission = result
                try {
                    host.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), REQUEST)
                } catch (_: RuntimeException) {
                    permission = null
                    result.error("permission", null, null)
                }
            }
            "start" -> {
                if (!granted) return result.error("permission", null, null)
                if (!available || !host.hasWindowFocus()) return result.error("unavailable", null, null)
                if (take?.running == true) return result.error("busy", null, null)
                val source = when (call.arguments) {
                    "MIC" -> MediaRecorder.AudioSource.MIC
                    "VOICE_RECOGNITION" -> MediaRecorder.AudioSource.VOICE_RECOGNITION
                    "UNPROCESSED" -> if (raw) MediaRecorder.AudioSource.UNPROCESSED
                        else return result.error("source", null, null)
                    else -> return result.error("source", null, null)
                }
                if (!capturing.compareAndSet(false, true)) return result.error("busy", null, null)
                cancel()
                val session = Take()
                take = session
                Thread({ session.record(source) }, "GuardME manual clip").start()
                result.success(null)
            }
            "poll" -> {
                val session = take ?: return result.error("cancelled", null, null)
                if (session.running) return result.success(session.progress)
                take = null
                val error = session.error
                if (error != null) return result.error(error, null, null)
                val bytes = session.audio ?: return result.error("empty", null, null)
                result.success(session.progress + mapOf("pcm" to bytes))
                bytes.fill(0)
            }
            "stop" -> {
                take?.finish = true
                result.success(null)
            }
            "cancel" -> {
                cancel()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    fun permissionResult() {
        val pending = permission
        permission = null
        pending?.success(granted)
    }

    fun cancel() {
        take?.discard()
        take = null
    }

    fun dispose() {
        cancel()
        val pending = permission
        permission = null
        pending?.error("cancelled", null, null)
        channel.setMethodCallHandler(null)
    }

    private class Take {
        @Volatile var finish = false
        @Volatile var running = true
        @Volatile private var cancelled = false
        @Volatile var progress: Map<String, Any> = mapOf("samples" to 0)
        var error: String? = null
        var audio: ByteArray? = null

        @Synchronized fun discard() {
            cancelled = true
            audio?.fill(0)
            audio = null
        }

        @SuppressLint("MissingPermission")
        fun record(source: Int) {
            val data = ShortArray(LIMIT)
            var input: AudioRecord? = null
            try {
                val mono = AudioFormat.CHANNEL_IN_MONO
                val format = AudioFormat.ENCODING_PCM_16BIT
                val minimum = AudioRecord.getMinBufferSize(RATE, mono, format)
                check(minimum > 0)
                input = AudioRecord(source, RATE, mono, format, maxOf(minimum, RATE))
                check(input.state == AudioRecord.STATE_INITIALIZED && input.sampleRate == RATE)
                if (cancelled) return
                input.startRecording()
                check(input.recordingState == AudioRecord.RECORDSTATE_RECORDING)
                val start = SystemClock.elapsedRealtime()
                var count = 0
                var peak = 0
                var clips = 0
                var sum = 0.0
                var loudest = 0.0
                while (!finish && !cancelled && count < LIMIT) {
                    val elapsed = SystemClock.elapsedRealtime() - start
                    if (elapsed >= 12000) break
                    if (elapsed > count * 1000L / RATE + 1500) {
                        error = "interrupted"
                        return
                    }
                    val n = input.read(data, count, minOf(320, LIMIT - count), AudioRecord.READ_NON_BLOCKING)
                    check(n >= 0)
                    if (n == 0) {
                        Thread.sleep(10)
                        continue
                    }
                    if (Build.VERSION.SDK_INT >= 29 && input.activeRecordingConfiguration?.isClientSilenced == true) {
                        error = "silenced"
                        return
                    }
                    var frame = 0.0
                    for (i in count until count + n) {
                        val value = abs(data[i].toInt())
                        if (value >= 32760) clips++
                        peak = maxOf(peak, value)
                        frame += value.toDouble() * value
                    }
                    sum += frame
                    count += n
                    val level = sqrt(frame / n)
                    loudest = maxOf(loudest, level)
                    progress = mapOf("rate" to input.sampleRate, "samples" to count,
                        "level" to level, "peak" to peak, "rms" to sqrt(sum / count),
                        "clipped" to clips, "maxRms" to loudest, "sourceId" to input.audioSource)
                }
                if (count == 0) error = "empty"
                synchronized(this) {
                    if (!cancelled && count > 0) {
                        val buffer = ByteBuffer.allocate(count * 2).order(ByteOrder.LITTLE_ENDIAN)
                        buffer.asShortBuffer().put(data, 0, count)
                        audio = buffer.array()
                    }
                }
            } catch (_: SecurityException) {
                error = "permission"
            } catch (_: Exception) {
                error = "unavailable"
            } finally {
                runCatching { input?.stop() }
                runCatching { input?.release() }
                data.fill(0)
                capturing.set(false)
                running = false
            }
        }
    }
}