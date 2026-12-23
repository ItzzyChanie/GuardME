"""One-off research on six public examples. Never submit a user's route."""
import json
from pathlib import Path
import time
from urllib.parse import urlencode
from urllib.request import Request, build_opener, HTTPRedirectHandler


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


def extract(city):
    out = Path(f"build/{city}O.json")
    route = Path(f"build/{city}R.json")
    if out.exists() or not route.exists():
        return True
    feature = json.loads(route.read_bytes())["features"][0]
    points = feature["geometry"]["coordinates"]
    props = feature["properties"]
    if "legs" in props:
        points = points[0]
    if len(points) > 120 or props.get("summary", props)["distance"] > 3000:
        return True
    line = ",".join(f"{y:.5f},{x:.5f}" for x, y, *_ in points)
    q = ("[out:json][timeout:12][maxsize:33554432];("
         f"way[highway](around:18,{line});"
         f'node[highway~"^(street_lamp|crossing)$"](around:18,{line});'
         ");out geom 500;")
    request = Request(
        "https://maps.mail.ru/osm/tools/overpass/api/interpreter",
        urlencode({"data": q}).encode(),
        {"User-Agent": "GuardME-Thesis/5D (+https://github.com/ItzzyChanie/GuardME)"})
    time.sleep(3)
    start = time.perf_counter()
    try:
        with build_opener(NoRedirect()).open(request, timeout=25) as response:
            raw = response.read(1500001)
        if len(raw) > 1500000:
            return False
        data = json.loads(raw)
        if data.get("remark") or len(data["elements"]) >= 500:
            return False
        out.write_bytes(raw)
        print(city, len(raw), round(1000 * (time.perf_counter() - start)), "ms")
        return True
    except Exception as error:
        print(city, type(error).__name__, getattr(error, "code", ""))
        return False


if __name__ == "__main__":
    for area in ("Manila", "Bohol", "Cebu", "Baguio", "Davao", "LosBanos"):
        if not extract(area):
            break
