"""Run with python -B -m unittest discover -s tool -p test_part5d_distribution.py"""
from datetime import datetime, timedelta
import json
import unittest
from zipfile import ZipFile
from io import BytesIO
import part5d_distribution as dist


class DistributionTest(unittest.TestCase):
    def setUp(self):
        index = json.loads((dist.ASSETS / "index.json").read_bytes())
        self.index = {k: index[k] for k in ("CebuWest", "CebuEast")}
        self.blobs = {k: dist.read_asset(dist.ASSETS, k, m)[0] for k, m in self.index.items()}
        self.at = datetime.fromisoformat(index["CebuEast"]["snapshot"])
        self.groups = {"cebu": list(self.index)}
        self.raw, self.files = dist.catalog(self.index, self.blobs, self.groups)
        self.cache = dist.Cache()

    def test_single_transfer_and_cached_repeat(self):
        size, gets = dist.scenario(self.raw, self.files, list(self.index), self.cache, self.at)
        self.assertEqual((size, gets), (len(next(iter(self.files.values()))), 1))
        self.assertEqual(dist.scenario(self.raw, self.files, ["CebuWest"], self.cache, self.at), (0, 0))
        self.assertEqual(self.raw, dist.catalog(self.index, self.blobs, self.groups)[0])

    def test_stale_future_and_uncovered_do_not_download(self):
        for days in (-1, 90, 120):
            self.assertEqual(dist.scenario(self.raw, {}, list(self.index), self.cache,
                                           self.at+timedelta(days=days)), (0, 0))
        self.assertEqual(dist.scenario(self.raw, {}, [], self.cache, self.at), (0, 0))

    def test_digest_damage_and_interruption_keep_good_cache(self):
        raw, files = dist.catalog(self.index, self.blobs, {k: [k] for k in self.index})
        dist.scenario(raw, files, ["CebuWest"], self.cache, self.at)
        good = self.cache.items.copy()
        key = json.loads(raw)["bundles"]["CebuEast"]["sha256"]
        for bad in [files[key][:-1], bytes(len(files[key]))]:
            with self.assertRaises(ValueError):
                dist.scenario(raw, {key: bad}, ["CebuEast"], self.cache, self.at)
            self.assertEqual(self.cache.items, good)

    def test_budget_rejects_and_evicts(self):
        entry = json.loads(self.raw)["bundles"]["cebu"]
        with self.assertRaises(ValueError):
            dist.Cache(1).request(entry, self.files)
        raw, files = dist.catalog(self.index, self.blobs, {k: [k] for k in self.index})
        cache = dist.Cache(max(map(len, files.values())))
        for name in ["CebuEast", "CebuWest", "CebuEast"]:
            self.assertEqual(dist.scenario(raw, files, [name], cache, self.at)[1], 1)
            self.assertLessEqual(cache.size, cache.budget)

    def test_distributable_contains_only_declared_osm_and_notice(self):
        with ZipFile(BytesIO(next(iter(self.files.values())))) as z:
            self.assertEqual(set(z.namelist()), {"NOTICE.txt", "index.json", "CebuWest.json.gz", "CebuEast.json.gz"})
            self.assertIn(b"opendatacommons.org", z.read("NOTICE.txt"))
            for key in self.index:
                self.assertEqual(z.read(key + ".json.gz"), self.blobs[key])

    def test_edge_crossing_beyond_inset_is_withheld(self):
        line = [(123.896, 10.31), (123.898, 10.31), (123.902, 10.31), (123.903, 10.31)]
        self.assertEqual(dist.selection(self.index, line), (["CebuWest", "CebuEast"], 1))
        self.assertEqual(dist.selection(self.index, line, cap=1), (["CebuWest"], 2))

    def test_transfer_arithmetic(self):
        self.assertEqual(dist.estimate(50000, 25000, 20, 6, 1.5), (1250000000, 135000000))
