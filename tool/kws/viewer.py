"""Optional live viewer query. Counts only, no audio requests or transcript export."""
from collections import Counter
import requests

terms = ["tulong", "tulog", "kulong", "help", "help me", "helpful",
         "guard me help", "tulungan nyo ako", "tulungan niyo ako"]
where = " OR ".join(f'"sentence" = \'{t}\'' for t in terms)
for split in ("test", "train"):
    try:
        response = requests.get("https://datasets-server.huggingface.co/filter",
            params=dict(dataset="sapinsapin/filipinospeechcorpus", config="default",
                        split=split, where=where, length=100), timeout=60)
        response.raise_for_status()
        data = response.json()
        print(split, data["num_rows_total"], "first page",
              Counter(item["row"]["sentence"] for item in data["rows"]),
              "partial", data.get("partial", "unknown"))
    except requests.RequestException as error:
        print(split, "unavailable", type(error).__name__)
