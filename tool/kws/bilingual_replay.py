"""Paired 6C.2 / 6C.3 generated-signal replay. No human speech or threshold fitting."""
from collections import Counter
import csv
import hashlib
import os
from pathlib import Path
from statistics import median
import struct
import subprocess
import tempfile

from bench import LABELS, audio
from compare_signals import signal
from stream_replay import replay


def measure(refs, queries):
    payload = bytearray(struct.pack(">i", len(refs) + len(queries)))
    seen = set()
    for idx, pcm in refs + [(-1, pcm) for _, _, pcm in queries]:
        digest = hashlib.sha256(pcm).digest()
        assert digest not in seen
        seen.add(digest)
        payload.extend(struct.pack(">ii", idx, len(pcm)))
        payload.extend(pcm)
    jars = os.pathsep.join(["build/stream.jar", "build/kws-stdlib.jar"])
    lines = subprocess.check_output(["java", "-Xmx128m", "-cp", jars,
                                     "com.example.guardme.BilingualReplayKt"],
                                    input=payload, timeout=120).decode().splitlines()
    results = []
    for (label, case, _), line in zip(queries, lines, strict=True):
        old, timing, outcome, best, *values = line.split("\t")
        metrics = dict(zip("count mfcc dtw total heap features".split(), map(int, values), strict=True))
        new = best if outcome == "CANDIDATE" else outcome
        results.append(dict(size=len(refs), label=label, case=case, legacy=old,
                            prediction=new, old_ns=int(timing), **metrics))
    return results


def report(rows):
    print("bank", rows[0]["size"], "heap", max(r["heap"] for r in rows),
          "features", rows[0]["features"])
    for field in ("legacy", "prediction"):
        print(field, [sum(r[field] == label for r in rows if r["label"] == label)
                      for label in LABELS], "FP", sum(r[field] in LABELS and r["label"] not in LABELS
                                                      for r in rows))
        print(Counter(r[field] for r in rows if r[field] not in LABELS))
    emitted = [r for r in rows if r["total"]]
    print("attempts", Counter(r["count"] for r in emitted))
    for field in ("old_ns", "mfcc", "dtw", "total"):
        values = [r[field] / 1e6 for r in emitted]
        print(field, round(median(values), 4), round(max(values), 4))


def run_all(folder):
    previous = replay(folder)
    with (folder / "manifest.csv").open() as f:
        manifest = list(csv.DictReader(f))
    queries = [(r["label"], r["condition"], audio(folder / r["file"]))
               for r in manifest if r["role"] == "eval"]
    refs = [(LABELS.index(r["label"]), audio(folder / r["file"]))
            for r in manifest if r["role"] == "ref"]
    centers = [330, 730, 1220, 1870, 2700, 3900]
    for take, delta in enumerate([-2, 1, -1, 3, -3]):
        for i, hz in enumerate(centers):
            refs.append((i if take < 2 else i+9, signal(hz+delta, seed=3000+take*10+i)))
    for i, hz in enumerate([5200, 5940, 6680]):
        for take in range(3):
            refs.append((6+i, signal(hz+take-1, seed=4000+i*10+take)))
    results = []
    for n in [6, 12, 18, 36, 45]:
        rows = measure(refs[:n], queries)
        if n == 6:
            assert all(r["legacy"] == ("-" if p["predicted"] == "No segment" else p["predicted"])
                       for r, p in zip(rows, previous, strict=True))
            assert not any(r["prediction"] in LABELS for r in rows)
        report(rows)
        results.extend(rows)
    # Additional stress cases kept separate from the original 66.
    extra = []
    for i, hz in enumerate(centers):
        pcm = signal(hz+2, seed=5000+i)
        extra.append((LABELS[i], "pause200", pcm[:16000] + bytes(6400) + pcm[16000:]))
        extra.append((LABELS[i], "long", signal(hz+2, length=48000, seed=5100+i)))
    stress = measure(refs, extra)
    print("stress", [(r["case"], r["label"], r["legacy"], r["prediction"]) for r in stress])
    results.extend(stress)
    with Path("build/bilingual.csv").open("w", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=list(results[0]))
        writer.writeheader()
        writer.writerows(results)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as temp:
        run_all(Path(temp))
