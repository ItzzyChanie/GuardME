package com.example.guardme

import java.io.*
import java.util.UUID
import javax.crypto.Cipher
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

internal enum class EnrollmentMode(val marker: String) {
    EXACT("complete.exact"), GUIDED("complete.guided"), EXCLUSION("exclude.personal")
}

/** Only completed sets enter the vault. All access runs off the UI thread. */
internal class VoiceProfile(val id: String, val phrase: Phrase, val created: Long,
                            val takes: List<Template>,
                            val mode: EnrollmentMode = EnrollmentMode.EXACT) : AutoCloseable {
    fun validate() {
        require(UUID.fromString(id).toString() == id && created > 0)
        val exclusion = mode == EnrollmentMode.EXCLUSION
        if (exclusion) {
            require(phrase.negative && takes.single().provenance == Provenance.PERSONAL_NEGATIVE)
        } else require(phrase.enrollmentEligible && takes.size == 3)
        TemplateLibrary().use { check ->
            for (t in takes) {
                require(t.phraseId == phrase.id)
                require(t.category == if (exclusion) Category.NEGATIVE else Category.PERSONAL)
                require(check.add(t) == Update.OK)
            }
        }
    }

    override fun close() = takes.forEach { it.close() }
}

internal class VoiceVault(
    private val file: File,
    private val key: (create: Boolean) -> SecretKey,
    private val replace: (File, File) -> Unit,
    private val forget: () -> Unit,
    private val excluded: Phrase? = null
) {
    companion object {
        private val lock = Any()
        private const val VERSION = 1
        private const val MAX = 200000
    }
    private val aad = (if (excluded == null) "guardme.voice.profile"
        else "guardme.voice.exclude." + excluded.id).toByteArray()

    private fun scope(mode: EnrollmentMode, phrase: Phrase) {
        require(if (excluded == null) mode != EnrollmentMode.EXCLUSION && phrase.enrollmentEligible
            else mode == EnrollmentMode.EXCLUSION && excluded == phrase && phrase.negative)
    }
    private val temp = File(file.parentFile, file.name + ".pending")

    private fun encode(p: VoiceProfile): ByteArray {
        scope(p.mode, p.phrase)
        p.validate()
        val bytes = object : ByteArrayOutputStream(MAX) {
            fun erase() = buf.fill(0)
        }
        try {
            with(DataOutputStream(bytes)) {
                writeInt(VERSION)
                writeUTF(p.mode.marker)
                writeUTF(p.id)
                writeUTF(p.phrase.id)
                writeLong(p.created)
                writeInt(p.takes.size)
                for (t in p.takes) {
                    writeUTF(t.id)
                    writeUTF(t.recording)
                    writeUTF(t.source)
                    writeUTF(t.pcmHash)
                    writeUTF(t.featureHash)
                    writeUTF(t.integrity)
                    writeInt(t.version)
                    writeInt(t.rate)
                    writeInt(t.samples)
                    writeInt(t.frameCount)
                    for (row in t.frames) for (v in row) writeDouble(v)
                }
            }
            return bytes.toByteArray()
        } finally { bytes.erase() }
    }

    private fun decode(data: ByteArray): VoiceProfile {
        val takes = mutableListOf<Template>()
        try {
            with(DataInputStream(ByteArrayInputStream(data))) {
                require(readInt() == VERSION)
                val marker = readUTF()
                val mode = EnrollmentMode.entries.single { it.marker == marker }
                val id = readUTF()
                val phrase = requireNotNull(Phrase.find(readUTF()))
                val created = readLong()
                scope(mode, phrase)
                val count = if (excluded == null) 3 else 1
                require(readInt() == count)
                repeat(count) {
                    val tid = readUTF()
                    val recording = readUTF()
                    val source = readUTF()
                    val pcm = readUTF()
                    val features = readUTF()
                    val integrity = readUTF()
                    val version = readInt()
                    val rate = readInt()
                    val samples = readInt()
                    val n = readInt()
                    require(n in 9..Template.MAX_FRAMES && available() >= n * 13 * 8)
                    val frames = Array(n) { DoubleArray(13) { readDouble() } }
                    takes.add(Template(tid, phrase.id,
                        if (excluded == null) Category.PERSONAL else Category.NEGATIVE,
                        phrase.language, recording, source,
                        if (excluded == null) Provenance.PERSONAL_CONSENT else Provenance.PERSONAL_NEGATIVE,
                        samples, n, frames,
                        pcm, features, integrity, version, rate))
                }
                require(available() == 0)
                return VoiceProfile(id, phrase, created, takes, mode).also { it.validate() }
            }
        } catch (e: Exception) {
            takes.forEach { it.close() }
            throw e
        }
    }

    private fun read(source: File): VoiceProfile {
        val size = source.length()
        require(size in 29L..MAX.toLong())
        val sealed = ByteArray(size.toInt())
        DataInputStream(source.inputStream()).use {
            it.readFully(sealed)
            require(it.read() == -1)
        }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key(false), GCMParameterSpec(128, sealed, 0, 12))
        cipher.updateAAD(aad)
        val data = cipher.doFinal(sealed, 12, sealed.size - 12)
        return try { decode(data) } finally { data.fill(0) }
    }

    fun load(): VoiceProfile? = synchronized(lock) {
        temp.delete() // Interrupted writes never count as commits.
        if (file.exists()) read(file) else null
    }

    /** Compare-and-swap rejects stale saves, including a replacement after deletion. */
    fun save(p: VoiceProfile, expected: String?) = synchronized(lock) {
        check(load()?.use { it.id } == expected)
        val data = encode(p)
        try {
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.ENCRYPT_MODE, key(expected == null))
            cipher.updateAAD(aad)
            require(cipher.iv.size == 12)
            val sealed = cipher.iv + cipher.doFinal(data)
            FileOutputStream(temp).use {
                it.write(sealed)
                it.fd.sync()
            }
            read(temp).use { check(it.id == p.id) }
            replace(temp, file)
        } finally {
            data.fill(0)
            temp.delete()
        }
    }

    fun delete() = synchronized(lock) {
        for (path in listOf(temp, file)) check(!path.exists() || path.delete())
        forget()
    }
}
