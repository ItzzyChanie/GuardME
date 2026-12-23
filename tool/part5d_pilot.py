"""Manual, one-pass public pilot. No personal GPS, redirects, retries or key output.

Run from the project root with Python 3.11. Uses the existing ignored key file.
Reuse is for the same study snapshot only. Never publish the raw responses.
"""
import json
from pathlib import Path
import time
from urllib.parse import urlencode
from urllib.request import Request, build_opener, HTTPRedirectHandler
from urllib.error import HTTPError

# Name, public start and end (longitude, latitude), provider mode.
SAMPLES = (
    ("Manila", (120.9823, 14.5846), (120.9883, 14.5856), "foot-walking"),
    ("Cebu", (123.8953, 10.3096), (123.899627, 10.314994), "driving-car"),
    ("Davao", (125.6083, 7.0656), (125.605387, 7.065114), "motorcycle"),
    ("Baguio", (120.5955, 16.4121), (120.6015, 16.4131), "foot-walking"),
    ("LosBanos", (121.2403, 14.1665), (121.2463, 14.1675), "driving-car"),
    ("Bohol", (124.115, 9.795), (124.121, 9.796), "motorcycle"),
    ("ManilaWalk", (120.9823, 14.5846), (120.9824103, 14.5797295), "foot-walking"),
)
GROUPS = (
    "service.police,service.fire_station,healthcare.hospital,healthcare.clinic_or_praxis,office.government,emergency.ambulance_station,emergency.marine_rescue,emergency.water_rescue,emergency.mountain_rescue",
    "healthcare.pharmacy,commercial.convenience,commercial.shopping_mall,commercial.supermarket,education.school,education.university,education.college",
)


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


def fetch(label, request):
    target = Path("build", label + ".json")
    if target.exists():
        return
    time.sleep(2)
    start = time.perf_counter()
    try:
        with build_opener(NoRedirect()).open(request, timeout=25) as response:
            raw = response.read(262145)
        if len(raw) > 262144 or not isinstance(json.loads(raw)["features"], list):
            raise ValueError()
        target.write_bytes(raw)
        print(label, len(raw), "B", round(1000 * (time.perf_counter() - start)), "ms")
    except HTTPError as error:
        print(label, error.code)
        if error.code in (401, 402, 403, 429):
            raise SystemExit("Stopped on provider denial")
    except Exception as error:
        print(label, type(error).__name__)


def main():
    keys = json.loads(Path("guardme.local.json").read_text(encoding="utf-8-sig"))
    Path("build").mkdir(exist_ok=True)

    def geo(path, **params):
        params["apiKey"] = keys["GEOAPIFY_API_KEY"]
        return Request("https://api.geoapify.com/" + path + "?" + urlencode(params))

    for area, a, b, mode in SAMPLES:
        if area != "ManilaWalk":
            xy = f"{a[0]},{a[1]}"
            for i, group in enumerate(GROUPS):
                fetch(area + str(i), geo("v2/places", categories=group,
                      filter=f"circle:{xy},1000", bias=f"proximity:{xy}", limit=20))
        if mode == "motorcycle":
            request = geo("v1/routing", mode=mode, avoid="highways|tolls",
                          waypoints="|".join(f"{y},{x}" for x, y in (a, b)),
                          details="instruction_details|route_details")
        else:
            fields = ["surface", "waytype", "waycategory"]
            if mode == "driving-car":
                fields.append("roadaccessrestrictions")
            body = {"coordinates": [a, b], "extra_info": fields,
                    "alternative_routes": {"target_count": 3}}
            request = Request(
                f"https://api.heigit.org/openrouteservice/v2/directions/{mode}/geojson",
                json.dumps(body).encode(),
                {"Content-Type": "application/json",
                 "Authorization": keys["OPENROUTESERVICE_API_KEY"]})
        fetch(area if area == "ManilaWalk" else area + "R", request)


if __name__ == "__main__":
    main()
