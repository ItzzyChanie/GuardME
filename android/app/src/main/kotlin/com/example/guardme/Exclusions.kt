package com.example.guardme

import java.util.UUID

/** Worker-only, one explicit take per word. Never called to learn from monitoring. */
internal class Exclusions(private val stores: Map<Phrase, VoiceVault>) {
    companion object {
        fun options(p: Phrase) = when (p) {
            Phrase.TULONG -> listOf(Phrase.TULOG, Phrase.KULONG)
            Phrase.HELP -> listOf(Phrase.HELPFUL)
            else -> emptyList()
        }

        fun extract(word: Phrase, owner: String, pcm: ByteArray, stop: () -> Boolean) =
            Template.extract(UUID.randomUUID().toString(), word, Category.NEGATIVE,
                UUID.randomUUID().toString(), owner, Provenance.PERSONAL_NEGATIVE, pcm, stop)
    }

    fun stored(words: List<Phrase>) = words.filter { word ->
        // A damaged slot remains removable. Monitoring refuses unreadable references.
        try { stores.getValue(word).load()?.use { true } == true } catch (_: Exception) { true }
    }.map { it.id }

    fun attach(profile: VoiceProfile, bank: TemplateLibrary) {
        for (word in options(profile.phrase)) {
            stores.getValue(word).load()?.use {
                val take = it.takes.single()
                check(it.phrase == word && take.source == profile.id && bank.add(take) == Update.OK)
            }
        }
    }

    fun add(vault: VoiceVault, word: Phrase, take: Template) {
        vault.load()!!.use { profile ->
            require(profile.id == take.source && word in options(profile.phrase))
            TemplateLibrary().use { bank ->
                for (ref in profile.takes) check(bank.add(ref) == Update.OK)
                attach(profile, bank)
                check(bank.add(take) == Update.OK)
            }
            val item = VoiceProfile(UUID.randomUUID().toString(), word, System.currentTimeMillis(),
                listOf(take), EnrollmentMode.EXCLUSION)
            stores.getValue(word).save(item, null)
        }
    }

    fun remove(word: Phrase) = stores.getValue(word).delete()
    fun clear() = stores.keys.forEach { remove(it) }
}
