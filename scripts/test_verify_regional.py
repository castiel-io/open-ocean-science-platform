"""Offline failure tests for selection, QC brackets and the annual comparison."""
from argparse import Namespace
from copy import deepcopy
import json
import unittest

from january_climate import normal, statistics
from january_profiles import interpolate
from january_selection import inventory, select
from verify_regional import DATA, ROOT, replay


class Selection(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.data = json.loads((DATA / "regional.json").read_bytes())
        cls.grid = json.loads((DATA / "woa-january.json").read_bytes())
        cls.results = json.loads((DATA / "regional-check.json").read_bytes())
        cls.files, _, cls.decisions, cls.rounds = inventory(ROOT / "docs/argo-january.csv")

    def test_offline(self):
        result = replay(Namespace(cache=None, index=None, compare_index=None))
        self.assertEqual(result["eligibility"], "recorded decisions")
        self.assertEqual(result["statistics"]["annual_per_interface"], 840)
        self.assertAlmostEqual(result["statistics"]["periods"][14]["delta"], .78372764929, 9)

    def test_missing_candidate(self):
        revised = self.files.copy()
        revised.pop(next(k for k in revised if k not in self.rounds))
        with self.assertRaisesRegex(ValueError, "Year-cell"):
            select(revised, self.decisions, self.data["coverage"])

    def test_swapped_decisions(self):
        d = self.decisions.copy()
        a = next(k for k, r in self.rounds.items() if r == 1 and d[k] == "accepted")
        b = next(k for k, r in self.rounds.items() if r == 2 and d[k] == "no_target_level")
        d[a], d[b] = d[b], d[a]
        with self.assertRaises(ValueError):
            select(self.files, d, self.data["coverage"])

    def test_target_bracketing(self):
        left = (80, 3, dict(s=34, t=12, z=79))
        right = dict(s=36, t=10, z=179)
        self.assertEqual(interpolate([left, (120, 4, right)], 100), ([3, 4], 35, 11))
        self.assertIsNone(interpolate([left, (120, 5, right)], 100))
        self.assertIsNone(interpolate([left, (120, 4, dict(right, z=179.01))], 100))
        self.assertIsNone(interpolate([left], 79.99))
        self.assertIsNone(interpolate([left], 80.01))
        self.assertEqual(interpolate([left], 80), ([3], 34, 12))

    def test_no_climatology_extrapolation(self):
        with self.assertRaisesRegex(ValueError, "outside"):
            normal(self.grid, -70, 24, 1000.1)
        with self.assertRaisesRegex(ValueError, "Missing WOA"):
            normal(self.grid, self.grid["lon"][0], self.grid["lat"][0], 0)

    def test_wrong_source_and_temperature(self):
        changed = deepcopy(self.data)
        level = changed["casts"][0]["levels"][2]
        level["source"] = [15, 17]
        with self.assertRaisesRegex(ValueError, "bracket"):
            statistics(changed, self.grid, self.results)
        level["source"] = [15, 16]
        level["t90"] += .001
        with self.assertRaisesRegex(ValueError, "Annual value mismatch"):
            statistics(changed, self.grid, self.results)

    def test_changed_annual_output(self):
        wrong = deepcopy(self.results)
        wrong["results"]["moon-native"]["annual"]["500"]["s"][15] += .0001
        with self.assertRaisesRegex(ValueError, "moon-native/500/s"):
            statistics(self.data, self.grid, wrong)


if __name__ == "__main__":
    unittest.main()
