"""Paired synthetic fixtures only. Run from worktree root after compile.ps1 and check_stream.ps1."""
import csv
import os
from pathlib import Path
from statistics import median, mean
import struct
import subprocess
import tempfile

from bench import LABELS, audio, family, run
from compare_signals import build


def replay(folder):
    build(folder)
    run(folder)  # Existing duplicate, source and speaker checks, plus the 1F comparator.
    with (folder / "manifest.csv").open() as f:
        rows = list(csv.DictReader(f))
    with (folder / "results/matrix.csv").open() as f:
        baseline = list(csv.DictReader(f))
    payload = bytearray(struct.pack(">i", len(rows)))
    for row in sorted(rows, key=lambda x: x["role"] != "ref"):
        buf = audio(folder / row["file"])
        idx = LABELS.index(row["label"]) if row["role"] == "ref" else -1
        payload.extend(struct.pack(">ii", idx, len(buf)))
        payload.extend(buf)
    jars = os.pathsep.join(["build/stream.jar", "build/kws-stdlib.jar"])
    process = subprocess.run(["java", "-Xmx128m", "-cp", jars,
                              "com.example.guardme.StreamReplayKt"], input=payload,
                             stdout=subprocess.PIPE, timeout=90, check=True)
    fields = ("segments start end ready init_ns frames frame_ns recognition_ns "
              "cpu_ns heap missing_samples").split()
    results = []
    for prior, line in zip(baseline, process.stdout.decode().splitlines(), strict=True):
        prediction, *numbers = line.split("\t")
        m = dict(zip(fields, map(int, numbers), strict=True))
        positive = prior["label"] in LABELS
        condition = prior["condition"]
        match = prediction in LABELS
        correct = (family(prediction) == family(prior["label"]) if positive else
                   prediction in ("No segment", "Rejected"))
        if m["segments"] > 1 or m["missing_samples"] != 0:
            raise ValueError("unexpected duplicate or missing injected samples")
        endpoint = ""
        if positive and m["segments"]:
            pad = {"quiet-after-click": 10000, "padding": 8000}.get(condition, 3200)
            end = round(float(prior["seconds"]) * 16000) - pad
            endpoint = (m["ready"] - end) / 16
        results.append(dict(id=prior["id"], slot=prior["label"], condition=condition,
                            baseline=prior["predicted"], baseline_ms=prior["processing_ms"],
                            predicted=prediction, correct=correct, positive=positive,
                            matched=match, delay_ms=endpoint, **m))
    return results


def report(rows):
    with Path("build/stream.csv").open("w", newline="") as out:
        w = csv.DictWriter(out, fieldnames=list(rows[0]))
        w.writeheader()
        w.writerows(rows)
    for slot in LABELS + ["unknown", "background"]:
        group = [r for r in rows if r["slot"] == slot]
        print(slot, sum(r["correct"] for r in group), "/", len(group))
    print("errors", [(r["id"], r["slot"], r["condition"], r["predicted"])
                     for r in rows if not r["correct"]])
    print("false positives", sum(r["matched"] and not r["positive"] for r in rows))
    print("misses", sum(not r["matched"] and r["positive"] for r in rows))
    print("segments", sum(r["segments"] for r in rows), "missing samples",
          sum(r["missing_samples"] for r in rows))
    frames = sum(r["frames"] for r in rows)
    print("frames", frames, "mean framing/VAD us", sum(r["frame_ns"] for r in rows)/frames/1000)
    print("peak observed heap", max(r["heap"] for r in rows))
    if all(r["cpu_ns"] >= 0 for r in rows):
        print("thread CPU ms", sum(r["cpu_ns"] for r in rows)/1e6, "audio s", frames/50)
    def stats(label, values):
        print(label, len(values), "ms mean/median/max", mean(values), median(values), max(values))
    stats("1F", [float(r["baseline_ms"]) for r in rows])
    stats("init", [r["init_ns"]/1e6 for r in rows])
    stats("DTW", [r["recognition_ns"]/1e6 for r in rows if r["segments"]])
    stats("total compute", [(r["frame_ns"]+r["recognition_ns"])/1e6 for r in rows])
    emitted = [r for r in rows if r["delay_ms"] != ""]
    stats("endpoint", [r["delay_ms"] for r in emitted])
    stats("endpoint plus matching", [r["delay_ms"]+r["recognition_ns"]/1e6 for r in emitted])


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as d:
        report(replay(Path(d)))
