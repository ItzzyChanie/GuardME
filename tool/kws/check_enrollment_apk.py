"""Inspect actual release DEX definitions with R8 mapping and Flutter AOT strings."""
from pathlib import Path
import re
import struct
import zipfile


def definitions(data):
    # DEX class_def -> type_id -> descriptor string. String table alone includes imports.
    def u32(pos):
        return struct.unpack_from("<I", data, pos)[0]

    for i in range(u32(96)):
        type_idx = u32(u32(100) + 32 * i)
        string_idx = u32(u32(68) + 4 * type_idx)
        pos = u32(u32(60) + 4 * string_idx)
        while data[pos] & 128:
            pos += 1
        yield data[pos+1:data.index(b"\0", pos+1)].decode("utf8", "replace")


def inspect():
    outputs = Path("build/app/outputs")
    mapping = (outputs / "mapping/release/mapping.txt").read_text(encoding="utf8")
    names = dict(re.findall(r"^com\.example\.guardme\.([\w$]+) -> (\S+):$", mapping, re.M))
    with zipfile.ZipFile(outputs / "flutter-apk/app-release.apk") as archive:
        dex = [archive.read(n) for n in archive.namelist() if n.endswith(".dex")]
        classes = {c for part in dex for c in definitions(part)}
        missing = []
        for name in ("VoiceMonitor MonitorGate VoiceSetup VoiceVault VoiceProfile EnrollmentDraft ForegroundAudio "
                     "AudioSession SpeechStream TemplateLibrary Template Phrase AcousticKeyword").split():
            mapped = names.get(name, "com.example.guardme." + name)
            found = "L" + mapped.replace(".", "/") + ";" in classes
            print(name, mapped, "defined" if found else "inspect inlining")
            if not found:
                missing.append(name)
        for marker in (b"guardme/voiceTest", b"guardme/enrollment", b"guardme.voice.enrollment.v1",
                       b"voice.profile", b"checkNextStart", b"availableNS=", b"Landroid/media/audiofx/NoiseSuppressor;", b"voiceCandidate", b"claimVoice", b"voiceVisible", b"voiceSessionId", b"exclude.personal", b"removeExclusion", b"complete.exact", b"complete.guided", b"confirm", b"inconsistent", b"Landroid/media/AudioRecord;",
                       b"AndroidKeyStore", b"AES/GCM/NoPadding", b"tulungan_contracted"):
            assert any(marker in part for part in dex), marker
        for abi in ("arm64-v8a", "armeabi-v7a", "x86_64"):
            aot = archive.read(f"lib/{abi}/libapp.so")
            for marker in (b"guardme/voiceTest", b"guardme/enrollment", b"Voice Enrollment",
                           b"voiceCandidate", b"claimVoice", b"voiceVisible", b"voiceSessionId", b"Triggered by Voice Detection", b"Test similar words", b"removeExclusion", b"Yes, use recording", b"Personal setup saved. Monitoring is off.", b"Save enrollment", b"Delete voice data"):
                assert marker in aot, (abi, marker)
            print(abi, "Flutter setup strings and channel present")
        assert not missing, missing


if __name__ == "__main__":
    inspect()
