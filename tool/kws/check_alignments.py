"""Read viewer metadata only, never dereference audio links."""
from collections import Counter, defaultdict
import re
import requests

DATASET = "SilencioNetwork/tagalog-filipino-speech"
REV = "9fd981c7c51c1406b4a6f93bab35bc090b8ab425"
terms = re.compile(r"\b(?:tulong|tulog|kulong|help|helpful|tulungan|guardme|guard)\b")
seen, speakers = set(), set()
counts = Counter()
durations = defaultdict(list)
voices = defaultdict(set)
tokens = 0
with requests.Session() as client:
    while len(seen) < 90:
        for size in (10, 5, 1):
            result = client.get("https://datasets-server.huggingface.co/rows",
                                params=dict(dataset=DATASET, config="default", split="test",
                                            offset=len(seen), length=size), timeout=30)
            if result.status_code != 422:
                break
        result.raise_for_status()
        data = result.json()
        if result.headers.get("X-Revision") != REV or data["num_rows_total"] != 90 or not data["rows"]:
            raise ValueError("revision or row count mismatch")
        for item in data["rows"]:
            if item["row_idx"] != len(seen) or "transcript" in item["truncated_cells"]:
                raise ValueError("missing, repeated or truncated row")
            row = item["row"]
            seen.add(item["row_idx"])
            speakers.add(row["speaker_id"])
            found = terms.findall(row["transcript"].casefold())
            counts.update(found)
            if len(row["words"]) != row["n_words"]:
                raise ValueError("alignment count")
            tokens += row["n_words"]
            matched = []
            for w in row["words"]:
                for term in terms.findall(w["text"].casefold()):
                    matched.append(term)
                    durations[term].append(round(w["end"]-w["start"], 3))
                    voices[term].add(row["speaker_id"])
                    if not 0 <= w["start"] < w["end"] <= row["duration"] + 0.001:
                        print("invalid boundary", term)
            if found != matched:
                print("alignment mismatch", len(seen))
print(len(seen), len(speakers), counts, tokens)
for term, times in durations.items():
    print(term, len(voices[term]), len(times), sorted(times))
print("shared speakers", len(voices["tulong"] & voices["tulog"]))
