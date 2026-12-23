"""Build compact ODbL road assets. Offline by default, fetch one public box explicitly."""
import argparse
from datetime import datetime, timezone
import gzip
import json
import math
from pathlib import Path
import re
import time
from urllib.parse import urlencode
from urllib.request import Request, build_opener, HTTPRedirectHandler

# Research samples only. The application discovers regions from the manifest.
BOXES = {
    "Manila": [120.9815, 14.5828, 120.9885, 14.586],
    "CebuWest": [123.8948, 10.309, 123.8996, 10.316],
    "CebuEast": [123.8992, 10.309, 123.9043, 10.316],
    "Davao": [125.6044, 7.0645, 125.6091, 7.0677],
    "Baguio": [120.5952, 16.411, 120.603, 16.414],
    "LosBanos": [121.2394, 14.166, 121.2467, 14.1695],
    "Bohol": [124.1135, 9.794, 124.121, 9.798],
}
FIELDS = set(("highway lit sidewalk sidewalk:left sidewalk:right sidewalk:both "
              "footway foot crossing crossing:signals kerb wheelchair access "
              "surface bridge tunnel layer motorcycle motorcycle:conditional "
              "vehicle motor_vehicle motorcar oneway covered").split())
SOURCE = "https://overpass-api.de/api/interpreter"
LICENSE = "© OpenStreetMap contributors · ODbL 1.0 · https://www.openstreetmap.org/copyright"
OUT = Path("assets/osm")
RAW = Path("build")


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


def compact(raw, region, bounds):
    if len(raw) > 1_500_000:
        raise ValueError("oversize response")
    data = json.loads(raw)
    timestamp = data["osm3s"]["timestamp_osm_base"]
    if datetime.fromisoformat(timestamp) > datetime.now(timezone.utc):
        raise ValueError("future snapshot")
    if "remark" in data or not 0 < len(data["elements"]) < 500:
        raise ValueError("empty, partial or capped extract, subdivide instead")
    records, seen = [], set()
    for item in data["elements"]:
        kind, key = item["type"], item["id"]
        if (kind, key) in seen or not isinstance(key, int) or key < 1:
            raise ValueError("duplicate or invalid OSM identifier")
        seen.add((kind, key))
        tags = {k: v for k, v in item["tags"].items() if k in FIELDS}
        if not tags.get("highway") or any(not isinstance(v, str) or len(v) > 256 for v in tags.values()):
            raise ValueError("invalid tags")
        if kind == "node" and tags["highway"] in ("crossing", "street_lamp"):
            points = [item]
        elif kind == "way" and len(item["geometry"]) >= 2:
            points = item["geometry"]
        else:
            raise ValueError("unexpected element")
        coords = []
        for pt in points:
            for field, limit in (("lat", 85), ("lon", 180)):
                value = pt[field]
                if not math.isfinite(value) or abs(value) > limit:
                    raise ValueError("bad coordinate")
                coords.append(round(value * 10_000_000))
        records.append([key, tags, coords])
    meta = dict(id=region, bounds=bounds, snapshot=timestamp, version=1)
    body = json.dumps(dict(**meta, source=SOURCE, license=LICENSE, records=records),
                      separators=(",", ":"), sort_keys=True, ensure_ascii=False).encode()
    blob = gzip.compress(body, compresslevel=9, mtime=0)
    if len(blob) > 131072 or len(body) > 524288:
        raise ValueError("subdivide large region")
    print(region, "records", len(records), "source", len(raw), "decoded", len(body), "gzip", len(blob))
    return meta, blob


def fetch(name, bounds, path):
    left, bottom, right, top = bounds
    box = f"{bottom},{left},{top},{right}"
    q = (f'[out:json][timeout:15][maxsize:33554432];(way[highway]({box});'
         f'node[highway~"^(street_lamp|crossing)$"]({box}););out geom 500;')
    request = Request(SOURCE + "?" + urlencode({"data": q}),
                      headers={"User-Agent": "GuardME-Thesis/5D (+https://github.com/ItzzyChanie/GuardME)"})
    start = time.perf_counter()
    with build_opener(NoRedirect()).open(request, timeout=38) as response:
        raw = response.read(1_500_001)
    print(name, "network ms", round(1000 * (time.perf_counter() - start)))
    compact(raw, name, bounds)
    path.write_bytes(raw)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--fetch", choices=BOXES, help="one missing pilot extract, no automatic retry")
    args = parser.parse_args()
    RAW.mkdir(exist_ok=True)
    OUT.mkdir(parents=True, exist_ok=True)
    index = OUT / "index.json"
    regions = json.loads(index.read_text(encoding="utf-8")) if index.exists() else {}
    for name, bounds in BOXES.items():
        if not re.fullmatch("[A-Za-z0-9_-]{1,48}", name):
            raise ValueError("invalid region")
        if not (0 < bounds[2]-bounds[0] <= .01 and 0 < bounds[3]-bounds[1] <= .01):
            raise ValueError("use a smaller region")
        path = RAW / (name + ".osm.json")
        if args.fetch == name and not path.exists():
            fetch(name, bounds, path)
        if path.exists():
            meta, blob = compact(path.read_bytes(), name, bounds)
            (OUT / (name + ".json.gz")).write_bytes(blob)
            regions[name] = meta
    index.write_text(json.dumps(regions, indent=2, sort_keys=True) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
