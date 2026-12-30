# Part 6C.1E | Data availability

Metadata only. No audio retained or processed. No candidate samples approved for adaptation, validation or evaluation.

## New evidence

[Silencio Network, Tagalog / Filipino Spontaneous Speech](https://huggingface.co/datasets/SilencioNetwork/tagalog-filipino-speech/blob/9fd981c7c51c1406b4a6f93bab35bc090b8ab425/README.md), [CC BY-NC 4.0](https://creativecommons.org/licenses/by-nc/4.0/). Reproduce with `python tool/kws/check_alignments.py`. The viewer's single test split has 90 rows from 16 speakers. Verified the revision, row continuity and 13,782 machine-aligned tokens against per-row totals. Scanned whole tokens in both human transcripts and alignment text. No mismatches or out-of-range target intervals detected. No transcription text, audio URLs or speaker IDs exported. A full-page request exceeded the viewer scan limit, so the audit uses small pages.

| Token | Occurrences | Speakers | Aligner duration |
|---|---:|---:|---|
| Tulong | 8 | 3 | 309–494 ms |
| Tulog | 3 | 2 | 311–340 ms |
| Kulong, Tulungan, Help, Helpful, GuardME, Guard | 0 each | 0 | unavailable |

Zero overlap between speakers saying Tulong and Tulog. These are embedded occurrences. Timestamps come from wav2vec2_mms. They provide extraction coordinates, with no proof of clean boundaries. The similar duration ranges also make duration a poor decision feature. A two-word exercise would confound identity and word choice and omit Kulong. The noncommercial terms require a separate use determination. No automatic clearance for an application.

[UP-DSP Philippine Languages Database repack](https://huggingface.co/datasets/sapinsapin/pld/blob/main/README.md) lists 50,993 Filipino items and Filipino-accented English lists under up-dsp-research terms. The viewer test split returned zero exact lowercase sentence matches for tulong, tulog, kulong, help, help me, helpful, guard me help, tulungan nyo ako or tulungan niyo ako. Train returned HTTP 503 on both attempts. Case, punctuation, contractions and other splits remain unresolved. No blanket absence claim or training permission.

[Onatmakunat's Lingua Libre Tulog](https://commons.wikimedia.org/wiki/File:LL-Q34057_(tgl)-Onatmakunat-Tulog.wav) is a 0.9 s Tagalog pronunciation listing under CC BY 4.0. One listed speaker, no verified paired word set. [English Help](https://en.wiktionary.org/wiki/help) links En-us-help.ogg. Individual rights and matching speakers not verified. Neither file was used.

## Existing evidence and extraction decision

Reused [6C.1D inventory](inventory.json) without downloading the FLEURS archives or repeating its scan. Verified unchanged Git blob ae5e322fce7e7e104752b93fd758006cfeca7cf5, six distinct listed hashes and 6,909 rows. No rehash of remote data. [FLEURS](https://huggingface.co/datasets/google/fleurs), CC BY 4.0, has 36 embedded Help (26/3/7 train/dev/test), nine Tulong (3/0/6) and one Helpful in train. No isolated matches. No existing per-word timecodes in this inventory. Even perfect alignment cannot supply missing Kulong and Tulog, the branded phrase or full requests. Preserve official evaluation boundaries.

[MSWC](https://mlcommons.org/words) CC BY 4.0, prior mirror audit found English, no Filipino folder. English target counts unverified. The Sagum corpus metadata conflict and limited viewer query from 1D remain unresolved. [Speech Commands](https://arxiv.org/abs/1804.03209) CC BY 4.0 provides English distractors and background samples. [RIRS_NOISES](https://www.openslr.org/28/) lists Apache 2.0, useful for controlled augmentation after component review. Generated digital silence can check rejection code. These do not establish human keyword reliability.

If rights and independent samples become available, retrieve only relevant rows. Listen locally with a qualified bilingual reviewer, inspect onset, final closure/nasal, adjacent speech, clipping, rate and noise. Keep parent clip, speaker and session linked. Reject incomplete or uncertain cuts. Preserve incidental sentence context as a separate test category. Never count cut and parent as independent. Record attribution, permitted uses and edit history.
