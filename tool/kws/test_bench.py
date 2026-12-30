import csv
import json
import math
from pathlib import Path
import struct
import tempfile
import unittest
import wave

from bench import FIELDS, audio, classify, run, summary, validate
from audit import normalize


def sample(i, role, label):
    return dict.fromkeys(FIELDS, "fixture") | dict(id=str(i), role=role,
        speaker=str(i), original=str(i), phrase=label, label=label, file=f"{i}.wav")


class Checks(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.folder = Path(self.tmp.name)
        self.rows = [sample(1, "ref", "Help"), sample(2, "eval", "Help"),
                     sample(3, "eval", "background")]
        with (self.folder / "manifest.csv").open("w", newline="") as f:
            writer = csv.DictWriter(f, fieldnames=FIELDS + ["file"])
            writer.writeheader()
            writer.writerows(self.rows)

    def tone(self, index, hz, rate=16000):
        with wave.open(str(self.folder / f"{index}.wav"), "wb") as f:
            f.setparams((1, 2, rate, 0, "NONE", ""))
            f.writeframes(struct.pack("<16000h", *[
                int(9000 * math.sin(2*math.pi*hz*i/16000)) if 3200 < i < 12800 else 0
                for i in range(16000)]))

    def test_export(self):
        for i, hz in enumerate((400, 401, 0), 1):
            self.tone(i, hz)
        run(self.folder)
        output = self.folder / "results"
        info = json.loads((output / "summary.json").read_text())
        self.assertEqual(info["rejected"], [1, 1])
        self.assertEqual(info["emergency_detected"], [1, 1])
        with (output / "matrix.csv").open() as f:
            rows = list(csv.DictReader(f))
        self.assertEqual(len(rows), 2)
        self.assertEqual(rows[1]["reason"], "weak")
        print([(r["predicted"], r["processing_ms"], r["init_ms"], r["heap_bytes"]) for r in rows])

    def test_wrong_rate(self):
        self.tone(1, 400, 8000)
        with self.assertRaises(ValueError):
            audio(self.folder / "1.wav")

    def test_duplicate_pcm(self):
        self.tone(1, 400)
        self.tone(2, 400)
        with self.assertRaisesRegex(ValueError, "duplicate PCM"):
            run(self.folder)

    def test_overlap(self):
        for key in ("speaker", "original", "id"):
            rows = [dict(r) for r in self.rows]
            rows[1][key] = rows[0][key]
            with self.assertRaises(ValueError):
                validate(rows)

    def test_metrics(self):
        def result(label, state):
            return classify(sample(2, "eval", label),
                f"Tulungan nyo ako\t0.21\t0.01\t{state}\ttest\t3\t1\t5\t0.32\t0.055")
        s = summary([result("Tulungan nyo'ko", "Acoustic candidate"),
                     result("Tulong", "Ambiguous"), result("unknown", "Acoustic candidate")])
        self.assertEqual(s["phrase"]["Tulungan nyo'ko"], [1, 1])
        self.assertEqual([s[k] for k in ("false_positive", "false_negative", "ambiguous")],
                         [1, 1, 1])
        self.assertIsNone(s["p95_ms"])

    def test_reference_bank(self):
        rows = self.rows + [sample(4, "ref", "Help"), sample(5, "ref", "Help"),
                            sample(6, "ref", "Helpful")]
        validate(rows)
        with self.assertRaisesRegex(ValueError, "reference label"):
            validate(rows + [sample(7, "ref", "Help")])
        with self.assertRaises(ValueError):
            validate([sample(1, "ref", "Tulog"), sample(2, "eval", "unknown")])
        with (self.folder / "manifest.csv").open("w", newline="") as f:
            writer = csv.DictWriter(f, fieldnames=FIELDS + ["file"])
            writer.writeheader()
            writer.writerows(rows)
        for i, hz in enumerate((400, 2301, 0, 401, 402, 2300), 1):
            self.tone(i, hz)
        run(self.folder)
        with (self.folder / "results" / "matrix.csv").open() as f:
            case = next(csv.DictReader(f))
        self.assertEqual(case["nearest"], "Helpful")
        self.assertEqual(case["predicted"], "Rejected")
        self.assertEqual(case["reason"], "Negative template closest")

    def test_text(self):
        self.assertEqual(normalize("Tulungan N’YO ako!"), "tulungan nyo ako")


if __name__ == "__main__":
    unittest.main()
