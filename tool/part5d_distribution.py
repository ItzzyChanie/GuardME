"""Offline sizing experiment, no server or network. Writes only under ignored build/.
Run from project root. Public OSM inputs only. Route fixtures never enter bundles.
"""
from collections import OrderedDict
from datetime import datetime, timedelta, timezone
import gzip
import hashlib
from io import BytesIO
import json
from math import ceil, cos, floor, radians
from pathlib import Path
import re
from zipfile import ZipFile, ZipInfo

ASSETS = Path('assets/osm')
BUILD = Path('build')
PILOTS = ('Manila', 'Cebu', 'Davao', 'Baguio', 'LosBanos', 'Bohol', 'ManilaWalk')
NOTICE = ('© OpenStreetMap contributors. Adapted by GuardME. '
          'https://www.openstreetmap.org/copyright\n'
          'Open Database License 1.0 https://opendatacommons.org/licenses/odbl/1-0/\n')
LIMIT = 2 * 1024 * 1024


def digest(data):
    return hashlib.sha256(data).hexdigest()


def encode(value):
    return json.dumps(value, sort_keys=True, separators=(',', ':')).encode()


def read_asset(root, name, meta):
    if not re.fullmatch('[a-zA-Z0-9_-]{1,48}', name) or meta['id'] != name or meta['version'] != 1:
        raise ValueError('invalid region metadata')
    path = root / (name + '.json.gz')
    if path.stat().st_size > 131072:
        raise ValueError('oversize package')
    blob = path.read_bytes()
    with gzip.GzipFile(fileobj=BytesIO(blob)) as f:
        raw = f.read(524289)
    if len(raw) > 524288:
        raise ValueError('oversize content')
    data = json.loads(raw)
    if any(data[k] != meta[k] for k in ('id', 'bounds', 'version', 'snapshot')):
        raise ValueError('wrong package')
    if not 0 < len(data['records']) < 500 or 'ODbL' not in data['license']:
        raise ValueError('invalid data')
    return blob, len(raw), len(data['records'])


def bundle(names, index, blobs):
    # Fixed archive dates and order give repeatable sizes and checksums.
    buf = BytesIO()
    with ZipFile(buf, 'w') as out:
        out.writestr(ZipInfo('NOTICE.txt'), NOTICE.encode())
        out.writestr(ZipInfo('index.json'), encode({k: index[k] for k in names}))
        for k in sorted(names):
            out.writestr(ZipInfo(k + '.json.gz'), blobs[k])
    return buf.getvalue()


def catalog(index, blobs, groups):
    files, entries = {}, {}
    for group, names in sorted(groups.items()):
        blob = bundle(names, index, blobs)
        if len(blob) > LIMIT:
            raise ValueError('split large bundle')
        key = digest(blob)
        files[key] = blob
        entries[group] = dict(sha256=key, size=len(blob), ids=sorted(names))
    return encode(dict(version=1, license=NOTICE, sections=index, bundles=entries)), files


def contains(bounds, p):
    w, s, e, n = bounds
    return w + .0001 <= p[0] <= e - .0001 and s + .0001 <= p[1] <= n - .0001


def selection(index, points, cap=4):
    # Same two-endpoint inset and edge cap as the bundled reader.
    counts = {}
    skipped = 0
    for a, b in zip(points, points[1:]):
        for key, meta in index.items():
            if not (contains(meta['bounds'], a) and contains(meta['bounds'], b)):
                continue
            if (key not in counts and len(counts) >= cap) or counts.get(key, 0) >= 512:
                continue
            counts[key] = counts.get(key, 0) + 1
            break
        else:
            skipped += 1
    return list(counts), skipped


class Cache:
    """Simulated byte-limited phone cache. Assumes trusted catalog for this study."""
    def __init__(self, budget=8 * 1024 * 1024):
        self.budget = budget
        self.items = OrderedDict()
        self.size = 0

    def request(self, entry, files):
        key = entry['sha256']
        if key in self.items:
            self.items.move_to_end(key)
            return 0
        if entry['size'] > min(self.budget, LIMIT):
            raise ValueError('over budget')
        raw = files[key]
        if len(raw) != entry['size'] or digest(raw) != key:
            raise ValueError('damaged download')
        while self.size + len(raw) > self.budget:
            self.size -= len(self.items.popitem(last=False)[1])
        self.items[key] = raw
        self.size += len(raw)
        return len(raw)


def scenario(raw, files, names, cache, at):
    data = json.loads(raw)
    cutoff = timedelta(days=90)
    wanted = {k for k in names if timedelta() <= at -
              datetime.fromisoformat(data['sections'][k]['snapshot']) < cutoff}
    sizes = [cache.request(e, files) for e in data['bundles'].values()
             if wanted.intersection(e['ids'])]
    return sum(sizes), sum(bool(x) for x in sizes)


def routes():
    for city in PILOTS:
        path = BUILD / (city + ('' if city == 'ManilaWalk' else 'R') + '.json')
        if not path.exists():
            print('missing private fixture', city)
            continue
        features = json.loads(path.read_bytes())['features']
        for i, feature in enumerate(features):
            geom = feature['geometry']
            if geom['type'] == 'MultiLineString':
                points, = geom['coordinates']
            else:
                points = geom['coordinates']
            yield city, i, points


def estimate(count, size, testers, previews, misses):
    return count * size, ceil(testers * previews * 30 * misses * size)


def main():
    index = json.loads((ASSETS / 'index.json').read_bytes())
    blobs = {}
    print('section,compressed_B,decoded_B,records,approx_box_km2')
    for key, meta in index.items():
        blobs[key], decoded, rows = read_asset(ASSETS, key, meta)
        w, s, e, n = meta['bounds']
        area = 111.195**2 * cos(radians((s+n)/2)) * (n-s) * (e-w)
        print(key, len(blobs[key]), decoded, rows, round(area, 3))
    # Compare a separate file per section with grouping both Cebu neighbors.
    fine = {k: [k] for k in index}
    grouped = {k: [k] for k in index if k not in ('CebuWest', 'CebuEast')}
    grouped['Cebu'] = ['CebuEast', 'CebuWest']
    samples = list(routes())
    at = max(datetime.fromisoformat(m['snapshot']) for m in index.values())
    for label, groups in [('individual', fine), ('grouped', grouped)]:
        raw, files = catalog(index, blobs, groups)
        root = BUILD / 'distribution-study' / label
        root.mkdir(exist_ok=True, parents=True)
        (root / 'catalog.json').write_bytes(raw)
        for key, blob in files.items():
            (root / (key + '.zip')).write_bytes(blob)
        print(label, 'catalog_B', len(raw), 'files_B', sum(map(len, files.values())))
        cache = Cache()
        print('fixture variant sections skipped_edges cold_B cold_GETs additional_B')
        for city, i, points in samples:
            names, skipped = selection(index, points)
            cold = scenario(raw, files, names, Cache(), at)
            warm = scenario(raw, files, names, cache, at)
            print(city, i+1, '+'.join(names) or '-', skipped, *cold, warm[0])
        print('cache_B', cache.size)
    print('sensitivity: sections, mean_B, total_B, 20-testers-month_B, 100-testers-month_B')
    for count in [10000, 50000, 100000, 250000]:
        for size in [10000, 25000, 64000]:
            total, t20 = estimate(count, size, 20, 6, 1.5)
            print(count, size, total, t20, estimate(count, size, 100, 6, 1.5)[1])


if __name__ == '__main__':
    main()
