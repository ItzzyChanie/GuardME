package com.example.guardme

import android.Manifest
import android.content.pm.PackageManager
import android.os.Handler
import android.os.Looper
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.system.Os
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import java.util.concurrent.Executors
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey

/** No PCM, reference input, validation override or SOS capability on this channel. */
internal class VoiceSetup(private val host: MainActivity, messenger: BinaryMessenger) {
    companion object {
        const val REQUEST = 7341
        private const val ALIAS = "guardme.voice.enrollment.v1"
        private val worker = Executors.newSingleThreadExecutor()
        private fun store() = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
    }

    private fun storage(alias: String, name: String, word: Phrase? = null) =
        VoiceVault(host.noBackupFilesDir.resolve(name), { create ->
            val keys = store()
            keys.getKey(alias, null) as? SecretKey ?: run {
                check(create && !keys.containsAlias(alias))
                KeyGenerator.getInstance("AES", "AndroidKeyStore").run {
                    init(KeyGenParameterSpec.Builder(alias,
                        KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                        .setBlockModes("GCM").setEncryptionPaddings("NoPadding").setKeySize(256).build())
                    generateKey()
                }
            }
        }, { from, to -> Os.rename(from.path, to.path) }, { store().deleteEntry(alias) }, word)
    private val vault = storage(ALIAS, "voice.profile")
    private val exclusions = Exclusions(Phrase.entries.filter { it.negative }.associateWith {
        storage("guardme.voice.exclude.v1." + it.id, "exclude." + it.id, it)
    })
    private var options = emptyList<Phrase>()
    private val channel = MethodChannel(messenger, "guardme/enrollment")
    private val main = Handler(Looper.getMainLooper())
    private val bank = TemplateLibrary()
    private var draft: EnrollmentDraft? = null
    private var audio: ForegroundAudio? = null
    private var permission: MethodChannel.Result? = null
    private var expected: String? = null
    private var writing = false
    private var destroyed = false
    private var interrupted = false

    private var editing = false
    val monitor = VoiceMonitor(host, messenger, vault, exclusions, worker) {
        editing || writing || audio != null || permission != null || destroyed
    }

    private val reviewed = host.resources.getStringArray(R.array.verified_voice_targets).toSet()
    private fun strict(p: Phrase) = p.qualifiedFor(reviewed) &&
        bank.availability(p).general >= 2
    private fun permitted() = host.checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
        PackageManager.PERMISSION_GRANTED

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "status" -> status(result, false)
                "open" -> {
                    editing = true
                    monitor.pause()
                    status(result, true)
                }
                "reset" -> {
                    if (audio != null || writing) result.error("busy", null, null)
                    else { discard(); result.success(null) }
                }
                "exit" -> { editing = false; cancel(); discard(); result.success(null) }
                "cancel" -> { cancel(); result.success(null) }
                "confirm", "reject" -> {
                    val current = draft
                    if (audio != null || writing || current == null || !current.needsConfirmation ||
                        current.phrase.id != call.arguments) {
                        result.success("retry")
                    } else {
                        val allow = call.method == "confirm" && permitted() && host.hasWindowFocus()
                        result.success(if (current.finish(allow, confirmed = allow)) "1" else "discarded")
                    }
                }
                "record" -> record(Phrase.find(call.arguments as? String ?: ""), result)
                "exclude" -> record(Phrase.find(call.arguments as? String ?: ""), result, true)
                "removeExclusion" -> {
                    val word = options.singleOrNull { it.id == call.arguments }
                    if (word == null || !canEdit() || writing || audio != null || permission != null)
                        result.success(false)
                    else {
                        writing = true
                        worker.execute {
                            val ok = runCatching { exclusions.remove(word) }.isSuccess
                            main.post { writing = false; result.success(ok) }
                        }
                    }
                }
                "save", "delete" -> write(call.method == "delete", result)
                else -> result.notImplemented()
            }
        }
    }

    private fun status(result: MethodChannel.Result, opening: Boolean) {
        worker.execute {
            var id: String? = null
            var words = emptyList<Phrase>()
            var label: String? = null
            val state = try {
                vault.load()?.use {
                    id = it.id
                    label = it.phrase.label
                    if (opening) words = Exclusions.options(it.phrase)
                    when {
                        it.mode == EnrollmentMode.GUIDED -> "guided"
                        strict(it.phrase) -> "saved"
                        else -> "verify"
                    }
                } ?: "empty"
            } catch (_: Exception) { "repair" }
            val choices = Phrase.entries.filter { it.enrollmentEligible }.associate { it.id to it.label }
            val ready = choices.keys.toList()
            val stored = exclusions.stored(words)
            main.post {
                if (opening) {
                    expected = id
                    options = if (monitor.testing) words else emptyList()
                }
                result.success(mapOf("state" to state, "label" to label,
                    "choices" to choices, "ready" to ready,
                    "options" to if (opening) options.associate { it.id to it.label } else emptyMap(),
                    "stored" to stored))
            }
        }
    }

    private fun write(delete: Boolean, result: MethodChannel.Result) {
        val current = draft
        val old = expected
        if (writing || audio != null || permission != null ||
            (!delete && (current == null || current.count != 3 || (current.mode == EnrollmentMode.EXACT && !strict(current.phrase))))) {
            result.error("busy", null, null)
            return
        }
        monitor.pause()
        writing = true
        worker.execute {
            val success = try {
                if (delete) {
                    exclusions.clear()
                    vault.delete()
                } else {
                    current!!.save(vault, old)
                    exclusions.clear()
                }
                true
            } catch (_: Exception) { false }
            main.post {
                writing = false
                if (success) discard()
                result.success(success)
            }
        }
    }

    private fun canEdit() = editing && monitor.testing && draft == null && expected != null &&
        host.hasWindowFocus()

    private fun record(p: Phrase?, result: MethodChannel.Result, exclude: Boolean = false) {
        monitor.pause()
        val owner = expected
        if (p == null || (if (exclude) !canEdit() || p !in options else !p.enrollmentEligible))
            return result.success("unavailable")
        if (audio != null || permission != null || writing || !host.hasWindowFocus())
            return result.success("busy")
        if (!permitted()) {
            permission = result
            try { host.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), REQUEST) }
            catch (_: Exception) { permission = null; result.success("denied") }
            return
        }
        val current = if (exclude) null else draft ?: EnrollmentDraft(p, bank,
            if (strict(p)) EnrollmentMode.EXACT else EnrollmentMode.GUIDED).also { draft = it }
        if (current != null && (current.phrase != p || current.count >= 3 || current.needsConfirmation))
            return result.success("retry")
        var pending: Template? = null
        val capture = if (current != null) ForegroundAudio(host, current) else ForegroundAudio(host) { pcm, stop ->
            try {
                pending = Exclusions.extract(p, requireNotNull(owner), pcm, stop)
                Decision(Outcome.NEGATIVE).asVerdict()
            } catch (_: Exception) { Decision(Outcome.QUALITY).asVerdict() }
        }
        if (!capture.start()) return result.success("busy")
        audio = capture
        interrupted = false
        var listening = false
        var processing = false
        fun checkResult() {
            if (capture.busy) {
                if (!listening && capture.state == AudioSession.State.CAPTURING && !interrupted) {
                    listening = true
                    channel.invokeMethod("listening", null)
                }
                if (!processing && capture.processing && !interrupted) {
                    processing = true
                    channel.invokeMethod("processing", null)
                }
                main.postDelayed({ checkResult() }, 50)
                return
            }
            val event = capture.poll()
            capture.close()
            audio = null
            val outcome = event?.verdict?.decision?.outcome
            val code = when {
                interrupted || capture.interrupted || destroyed || !host.hasWindowFocus() || current !== draft -> "interrupted"
                !permitted() || capture.state == AudioSession.State.DENIED -> "denied"
                capture.state == AudioSession.State.TIMEOUT -> "timeout"
                event == null -> "interrupted"
                event.limited -> "cutoff"
                event.clipped > 0 -> "clipped"
                outcome == Outcome.QUALITY -> "quality"
                outcome == Outcome.AMBIGUOUS && current?.mode == EnrollmentMode.GUIDED -> "inconsistent"
                outcome == Outcome.MISMATCH -> "mismatch"
                outcome == Outcome.NEGATIVE && exclude && canEdit() && owner == expected -> "exclude"
                outcome == Outcome.CANDIDATE -> "accepted"
                else -> "retry"
            }
            if (current == null) {
                val take = pending
                if (code != "exclude" || take == null) {
                    take?.close()
                    result.success(code)
                    return
                }
                writing = true
                worker.execute {
                    val ok = runCatching { take.use { exclusions.add(vault, p, it) } }.isSuccess
                    main.post { writing = false; result.success(if (ok) "stored" else "retry") }
                }
                return
            }
            if (code == "accepted" && current.needsConfirmation) {
                result.success("confirm")
                return
            }
            val accepted = current.finish(code == "accepted")
            result.success(if (accepted) current.count.toString() else if (code == "accepted") "retry" else code)
        }
        checkResult()
    }

    fun permissionResult() {
        permission?.success(if (permitted()) "granted" else "denied")
        permission = null
    }

    fun cancel() {
        interrupted = true
        audio?.close()
    }

    private fun discard() {
        val old = draft
        draft = null
        worker.execute { old?.close() }
    }

    fun destroy() {
        destroyed = true
        monitor.destroy()
        channel.setMethodCallHandler(null)
        permission?.success("interrupted")
        permission = null
        cancel()
        discard()
        worker.execute { bank.close() }
    }
}
