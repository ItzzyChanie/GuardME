"""Optional one-region sizing study. Requires pyosmium 4.2 and an ignored PBF.
No downloads, writes, GPS, credentials, APK changes or network operations.
"""
from collections import defaultdict, Counter
from datetime import datetime
import gzip
import json
from math import hypot, radians, cos, ceil
import os
from pathlib import Path
from time import perf_counter, process_time

os.environ.setdefault("OSMIUM_POOL_THREADS", "1")
import osmium
from osm_regions import FIELDS, LICENSE
from part5d_distribution import bundle, encode, digest, selection, routes

SOURCE = "https://download.openstreetmap.fr/extracts/asia/philippines/central_visayas-latest.osm.pbf"
PBF = Path("build/central_visayas.osm.pbf")
UNIT = 10_000_000
STEP = 95_000
PAD = 2_000


def collect():
    source = osmium.FileProcessor(str(PBF), osmium.osm.NODE | osmium.osm.WAY)
    stamp = source.header.get("osmosis_replication_timestamp")
    datetime.fromisoformat(stamp)
    cells = defaultdict(list)
    counts = Counter()
    keys = Counter()
    for obj in source.with_locations("sparse_mem_array").with_filter(osmium.filter.KeyFilter("highway")):
        if obj.is_node():
            kind = obj.tags["highway"]
            if kind not in ("crossing", "street_lamp"):
                continue
            points = [obj.location]
        else:
            kind = "way"
            points = [n.location for n in obj.nodes]
            if len(points) < 2 or any(not p.valid() for p in points):
                counts["incomplete"] += 1
                continue
        tags = {t.k: t.v for t in obj.tags if t.k in FIELDS}
        if any(len(v) > 256 for v in tags.values()):
            counts["oversize_tag"] += 1
            continue
        if kind == "way":
            keys.update(tags.keys())
        counts[kind] += 1
        xy = [(p.x, p.y) for p in points]
        record = encode([obj.id, tags, [v for x, y in xy for v in (y, x)]])
        # Conservative segment envelopes. Include full intersecting ways in each
        # study cell. Pads duplicate edge features, but never duplicate IDs per cell.
        targets = set()
        prev = xy[0]
        for x, y in xy:
            for i in range((min(prev[0], x)-PAD)//STEP, (max(prev[0], x)+PAD)//STEP+1):
                for j in range((min(prev[1], y)-PAD)//STEP, (max(prev[1], y)+PAD)//STEP+1):
                    targets.add((i, j))
            prev = (x, y)
        for target in targets:
            cells[target].append(record)
    print("source_B", PBF.stat().st_size, "snapshot", stamp, "counts", dict(counts))
    print("way_keys", {k: keys[k] for k in ("lit", "sidewalk", "surface", "access", "motorcycle")})
    return stamp, cells


def split(west, south, step, rows):
    for dx in (0, 1):
        for dy in (0, 1):
            w, s = west + step*dx, south + step*dy
            subset = []
            for row in rows:
                coords = json.loads(row)[2]
                y0, x0 = coords[:2]
                for y, x in zip(coords[::2], coords[1::2]):
                    if (min(x, x0) <= w+step+PAD and max(x, x0) >= w-PAD and
                            min(y, y0) <= s+step+PAD and max(y, y0) >= s-PAD):
                        subset.append(row)
                        break
                    y0, x0 = y, x
            if subset:
                yield w, s, step, subset


def package(w, s, step, stamp, rows):
    name = f"cv_{w}_{s}_{step}"
    bounds = [(w-PAD)/UNIT, (s-PAD)/UNIT, (w+step+PAD)/UNIT, (s+step+PAD)/UNIT]
    meta = dict(version=1, id=name, bounds=bounds, snapshot=stamp)
    raw = encode(dict(**meta, license=LICENSE, source=SOURCE))[:-1] + b',"records":[' + b','.join(rows) + b']}'
    blob = gzip.compress(raw, compresslevel=6, mtime=0)
    return name, meta, blob, len(raw)


def summarize(label, numbers):
    ordered = sorted(numbers)
    if ordered:
        print(label, "count", len(ordered), "total", sum(ordered), "p50", ordered[len(ordered)//2],
              "p95", ordered[(len(ordered)-1)*95//100], "max", ordered[-1])


def length(a, b):
    return 111195*hypot(b[1]-a[1], (b[0]-a[0])*cos(radians(a[1])))


def main():
    wall, cpu = perf_counter(), process_time()
    stamp, cells = collect()
    print("collect_s", round(perf_counter()-wall, 2), "cell_records", sum(map(len, cells.values())))
    sections, blobs, by_id = {}, {}, {}
    rejected = Counter()
    while cells:
        (x, y), rows = cells.popitem()
        todo = [(x*STEP, y*STEP, STEP, rows)]
        while todo:
            w, s, step, records = todo.pop()
            name, meta, blob, size = package(w, s, step, stamp, records)
            if len(records) >= 500 or size > 524288 or len(blob) > 131072:
                if step <= STEP//8:
                    raise ValueError("unresolved dense cell")
                rejected[step] += 1
                todo.extend(split(w, s, step//2, records))
                continue
            sections[name], blobs[name] = meta, blob
            by_id[name] = (x, y)
    print("subdivided", dict(rejected))
    sections = dict(sorted(sections.items()))
    summarize("accepted_cell_B", map(len, blobs.values()))
    print("flat_index_B", len(encode(sections)))
    for width in (1, 2, 4, 10):
        study(width, sections, blobs, by_id)
    print("elapsed_s", round(perf_counter()-wall, 2), "cpu_s", round(process_time()-cpu, 2))
    if os.name == 'nt':
        import ctypes
        from ctypes import wintypes
        class Counters(ctypes.Structure):
            _fields_ = [('cb', wintypes.DWORD), ('faults', wintypes.DWORD),
                        ('peak', ctypes.c_size_t), ('remaining', ctypes.c_size_t*7)]
        counters = Counters()
        counters.cb = ctypes.sizeof(counters)
        if ctypes.windll.psapi.GetProcessMemoryInfo(wintypes.HANDLE(-1), ctypes.byref(counters), counters.cb):
            print("peak_working_set_B", counters.peak)


def study(width, sections, blobs, coordinates):
    print("group width", width)
    groups, by_id = defaultdict(list), {}
    for name, (x, y) in coordinates.items():
        by_id[name] = (x//width, y//width)
        groups[by_id[name]].append(name)
    sizes, catalog = {}, {}
    for group, ids in groups.items():
        archive = bundle(ids, sections, blobs)
        sizes[group] = len(archive)
        catalog[str(group)] = dict(sha256=digest(archive), size=len(archive))
    summarize("grouped_zip_B", sizes.values())
    print("locator_B", len(encode(catalog)), "largest_group_sections", max(map(len, groups.values())))
    if width == 1:
        # The release version and coarse grid rule determine the lookup path.
        # Each locator includes only bundle digests and sizes for one parent.
        parents = defaultdict(dict)
        for x, y in groups:
            parents[x//10, y//10][str((x, y))] = catalog[str((x, y))]
        locators = {k: len(encode(entries)) for k, entries in parents.items()}
        summarize("locator_shard_B", locators.values())
        seen, seen_parents = set(), set()
        for city, i, line in routes():
            if city not in ("Cebu", "Bohol"):
                continue
            names, skipped = selection(sections, densify(line), cap=8)
            wanted = {by_id[name] for name in names}
            parents_needed = {(x//10, y//10) for x, y in wanted}
            def cost(keys, areas):
                return sum(sizes[k] for k in keys) + sum(locators[k] for k in areas)
            print(city, i+1, "fresh_B", cost(wanted, parents_needed),
                  "fresh_GETs", len(wanted) + len(parents_needed),
                  "added_B", cost(wanted-seen, parents_needed-seen_parents))
            seen.update(wanted)
            seen_parents.update(parents_needed)
    for city, i, original in routes():
        if city not in ('Cebu', 'Bohol'):
            continue
        options = [(original, 4)]
        if width == 1:
            options.extend([(original, 8), (densify(original), 8)])
        for line, cap in options:
            replay(city, i, line, cap, sections, blobs, sizes, by_id)


def densify(line):
    # Geometry-only eligibility study. Original route observations are untouched.
    points = [line[0]]
    for a, b in zip(line, line[1:]):
        n = max(1, ceil(length(a, b)/15))
        for j in range(1, n+1):
            points.append([a[k]+(b[k]-a[k])*j/n for k in range(2)])
    return points


def replay(city, i, line, cap, sections, blobs, sizes, by_id):
    # Count cold body bytes. Transport headers and locator are additional.
    names, skipped = selection(sections, line, cap)
    used = {by_id[name] for name in names}
    selected = {k: sections[k] for k in names}
    edges = list(zip(line, line[1:]))
    total = sum(length(a, b) for a, b in edges)
    inside = sum(length(a, b) for a, b in edges if selection(selected, [a, b])[0])
    print(city, i+1, "vertices", len(line), "cap", cap, "cells", len(names), "groups", len(used), "eligible_pct", round(inside*100/total, 1),
          "skipped_edges", skipped, "raw_cells_B", sum(len(blobs[k]) for k in names),
          "zip_B", sum(sizes[g] for g in used))




if __name__ == "__main__":
    main()
