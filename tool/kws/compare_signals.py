"""Compare generated signal paths. No human speech or production accuracy claims."""
import csv
import math
from pathlib import Path
import random
import struct
import tempfile
import wave

from bench import FIELDS, LABELS, run


def signal(hz, *, seed, amplitude=9000, length=9600, pad=3200,
           dc=0, noise=0, click=False):
    rng = random.Random(seed)
    phase = rng.random() * 2 * math.pi
    samples = []
    for i in range(-pad, length + pad):
        v = dc + rng.randint(-noise, noise)
        if 0 <= i < length:
            frequency = hz if i < length // 2 else hz + 275
            v += round(amplitude * math.sin(phase + 2 * math.pi * frequency * i / 16000))
        if click and i == -pad + 100:
            v = 29000
        samples.append(v)
    return struct.pack(f"<{len(samples)}h", *samples)


def build(folder):
    rows = []

    def add(role, label, condition, pcm):
        number = str(len(rows) + 1)
        name = number + ".wav"
        with wave.open(str(folder / name), "wb") as f:
            f.setparams((1, 2, 16000, 0, "NONE", ""))
            f.writeframes(pcm)
        rows.append(dict(id=number, source="synthetic-617", rights="generated",
                         speaker=role, original=number, role=role, phrase=label,
                         label=label, language="none", condition=condition, file=name))

    # Each case is independently synthesized. Labels designate routing slots only.
    for i, hz in enumerate([330, 730, 1220, 1870, 2700, 3900]):
        label = LABELS[i]
        add("ref", label, "reference", signal(hz, seed=617+i))
        for condition, options in [
            ("normal", {}), ("quiet", dict(amplitude=130)),
            ("loud", dict(amplitude=29000)), ("fast", dict(length=7200)),
            ("slow", dict(length=12480)), ("padding", dict(pad=8000)),
            ("noise", dict(noise=120)), ("offset", dict(dc=4500)),
            ("quiet-after-click", dict(click=True, amplitude=150, pad=10000)),
        ]:
            add("eval", label, condition, signal(hz+2, seed=1000+len(rows), **options))
    add("eval", "background", "silence", bytes(32000))
    add("eval", "background", "DC only", bytes([4, 5])*16000)
    add("eval", "background", "impulse", bytes(16000)+b"\xff\x70"+bytes(15998))
    for i in range(3):
        add("eval", "background", "broadband",
            signal(0, seed=800+i, amplitude=0, noise=1000*(i+1)))
        add("eval", "unknown", "unrelated", signal(5200+i*740, seed=900+i))
        add("eval", "unknown", "fragment", signal(330+i*400, seed=990+i, length=1600))
    with (folder / "manifest.csv").open("w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=FIELDS + ["file"])
        w.writeheader()
        w.writerows(rows)


def compare():
    with tempfile.TemporaryDirectory() as d:
        folder = Path(d)
        build(folder)
        for baseline in (True, False):
            run(folder, baseline=baseline)
        matrices = []
        for name in ("original", "results"):
            out = folder / name
            print(name, (out / "summary.json").read_text())
            with (out / "matrix.csv").open() as f:
                matrices.append(list(csv.DictReader(f)))
        if [r["id"] for r in matrices[0]] != [r["id"] for r in matrices[1]]:
            raise ValueError("unpaired output")
        with Path("build/synthetic-comparison.csv").open("w", newline="") as f:
            writer = csv.DictWriter(f, fieldnames=matrices[0][0].keys())
            writer.writeheader()
            for a, b in zip(*matrices, strict=True):
                writer.writerows([a, b])
                if a["result"] != b["result"]:
                    print(a["id"], a["label"], a["condition"], a["result"], b["result"])


if __name__ == "__main__":
    compare()
