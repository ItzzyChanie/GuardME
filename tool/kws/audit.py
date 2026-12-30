"""Audit public metadata only. Never download audio or emit transcripts."""
import hashlib
import json
import re
import requests

REV = "70bb2e84b976b7e960aa89f1c648e09c59f894dd"
TERMS = ("help", "help me", "guardme help", "guard me help", "helpful",
         "tulong", "tulog", "kulong", "tulungan", "tulungan nyoko",
         "tulungan nyo ko", "tulungan nyo ako", "tulungan niyo ako",
         "tulungan niyoko", "tulungan niyo ko", "tulungan ninyo ako")


def normalize(s):
    return " ".join(re.findall(r"\w+", s.casefold().replace("’", "").replace("'", "")))


def inspect(locale, split):
    path = f"data/{locale}/{split}.tsv"
    url = f"https://huggingface.co/datasets/google/fleurs/resolve/{REV}/{path}"
    response = requests.get(url, timeout=30)
    response.raise_for_status()
    raw = response.content
    rows = [line.split("\t") for line in raw.decode("utf8").splitlines()]
    if not rows or any(len(r) < 4 or not r[1].endswith(".wav") for r in rows):
        raise ValueError(path)
    ids = {r[1] for r in rows}
    if len(rows) != len(ids):
        raise ValueError("duplicate file")
    texts = [normalize(r[2]) for r in rows]
    counts = {}
    for term in TERMS:
        hits = [s for s in texts if f" {term} " in f" {s} "]
        if hits:
            counts[term] = [len(hits), len(set(hits)), hits.count(term)]
    return ids, dict(path=path, sha256=hashlib.sha256(raw).hexdigest(),
                     bytes=len(raw), rows=len(rows), hits_unique_exact=counts)


if __name__ == "__main__":
    seen, files = set(), []
    for language in ("fil_ph", "en_us"):
        for subset in ("train", "dev", "test"):
            paths, record = inspect(language, subset)
            if seen & paths:
                raise ValueError("repeated filename across partitions")
            seen.update(paths)
            files.append(record)
    print(json.dumps(dict(source="google/fleurs", revision=REV,
                          license="CC-BY-4.0", terms=TERMS, files=files), indent=2))
