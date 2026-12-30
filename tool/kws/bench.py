"""Offline diagnostics. Run from the isolated worktree root."""
import csv
import hashlib
import json
import math
from pathlib import Path
import statistics
import struct
import subprocess
import sys
import wave
from collections import Counter

LABELS = ["Help", "Help me", "GuardME help", "Tulong", "Tulungan nyo'ko",
          "Tulungan nyo ako"]
REFERENCES = LABELS + ["Tulog", "Kulong", "Helpful"]
NEG = ["confusable", "unknown", "background", "incidental"]
FIELDS = "id source rights speaker original role phrase label language condition".split()


def validate(rows):
    if not 2 <= len(rows) <= 512:
        raise ValueError("expected 2 to 512 clips")
    refs = Counter()
    for row in rows:
        for key in FIELDS:
            value = row[key]
            if not value.strip() or value[0] in "=+-@\t\r\n":
                raise ValueError(key)
        if row["role"] == "ref":
            if row["label"] not in REFERENCES or refs[row["label"]] >= 3:
                raise ValueError("reference label")
            refs[row["label"]] += 1
        elif row["role"] != "eval" or row["label"] not in LABELS + NEG:
            raise ValueError("role or label")
    if not any(refs[k] for k in LABELS) or sum(refs.values()) == len(rows):
        raise ValueError("need both references and evaluation")
    for key in ("id", "original"):
        if len({r[key] for r in rows}) != len(rows):
            raise ValueError("duplicate " + key)
    speakers = {r["speaker"] for r in rows if r["role"] == "ref"}
    if any(r["speaker"] in speakers for r in rows if r["role"] == "eval"):
        raise ValueError("speaker overlap")


def audio(path):
    with wave.open(str(path)) as f:
        n = f.getnframes()
        if f.getparams()[:3] != (1, 2, 16000) or not 1600 <= n <= 192000:
            raise ValueError("expected mono 16 kHz PCM16, 0.1 to 12 seconds")
        pcm = f.readframes(n)
        if len(pcm) != 2*n:
            raise ValueError("truncated WAV")
        return pcm


def family(label):
    return LABELS[-1] if label == LABELS[-2] else label


def classify(row, line, version="6C.1F"):
    nearest, score, gap, state, reason, ms, init, heap, limit, margin = line.split("\t")
    pred = nearest if state == "Acoustic candidate" else state
    truth = row["label"]
    hit = family(pred) == family(truth) if truth in LABELS else pred == "Rejected"
    result = "ambiguous" if pred == "Ambiguous" else "correct" if hit else "incorrect"
    return {**row, "engine": f"JVM MFCC-DTW {version}", "predicted": pred,
            "nearest": nearest, "distance": score, "gap": gap, "max_distance": limit,
            "min_gap": margin, "reason": reason, "result": result,
            "processing_ms": float(ms), "init_ms": float(init), "heap_bytes": int(heap)}


def summary(rows):
    lat = sorted(r["processing_ms"] for r in rows)
    pos = [r for r in rows if r["label"] in LABELS]
    neg = [r for r in rows if r["label"] in NEG]
    fn = sum(r["predicted"] not in LABELS for r in pos)
    fp = sum(r["predicted"] in LABELS for r in neg)
    def correct(group):
        return [sum(r["result"] == "correct" for r in group), len(group)]
    return dict(emergency_detected=[len(pos)-fn, len(pos)], rejected=correct(neg),
                false_positive=fp, false_negative=fn,
                ambiguous=sum(r["result"] == "ambiguous" for r in rows),
                phrase={p: correct([r for r in rows if r["phrase"] == p])
                        for p in sorted({r["phrase"] for r in rows})},
                confusion={t: Counter(r["predicted"] for r in rows if r["label"] == t)
                           for t in LABELS + NEG},
                median_ms=statistics.median(lat), worst_ms=max(lat),
                max_heap_snapshot_bytes=max(r.get("heap_bytes", 0) for r in rows),
                p95_ms=lat[math.ceil(.95*len(lat))-1] if len(lat) >= 100 else None)


def run(folder, *, baseline=False):
    with (folder / "manifest.csv").open(encoding="utf-8-sig", newline="") as f:
        rows = [{k: r[k] for k in FIELDS + ["file"]} for r in csv.DictReader(f)]
    validate(rows)
    if baseline:
        refs = [r["label"] for r in rows if r["role"] == "ref"]
        if len(set(refs)) != len(refs) or any(t not in LABELS for t in refs):
            raise ValueError("1C supports only one reference per positive label")
    batch = bytearray(struct.pack(">i", len(rows)))
    seen = set()
    cases = []
    for row in sorted(rows, key=lambda r: r["role"] != "ref"):
        path = (folder / row.pop("file")).resolve()
        if not path.is_relative_to(folder.resolve()):
            raise ValueError("outside dataset")
        pcm = audio(path)
        digest = hashlib.sha256(pcm).digest()
        if digest in seen:
            raise ValueError("duplicate PCM")
        seen.add(digest)
        index = -1
        if row["role"] == "ref":
            index = REFERENCES.index(row["label"])
        else:
            row["seconds"] = len(pcm)/32000
            cases.append(row)
        batch.extend(struct.pack(">ii", index, len(pcm)))
        batch.extend(pcm)
    jar = "kws-original" if baseline else "kws"
    version = "11c17b1" if baseline else "6C.1F"
    result = subprocess.run(["java", "-Xmx128m", "-cp", f"build/{jar}.jar;build/kws-stdlib.jar",
                             "com.example.guardme.BatchKt"], input=batch,
                            stdout=subprocess.PIPE, check=True, timeout=120)
    lines = result.stdout.decode().splitlines()
    output = [classify(r, l, version) for r, l in zip(cases, lines, strict=True)]
    out = folder / ("original" if baseline else "results")
    out.mkdir()
    with (out / "matrix.csv").open("w", newline="", encoding="utf8") as f:
        writer = csv.DictWriter(f, fieldnames=list(output[0]))
        writer.writeheader()
        writer.writerows(output)
    (out / "summary.json").write_text(json.dumps(summary(output), indent=2))


if __name__ == "__main__":
    run(Path(sys.argv[1]))
