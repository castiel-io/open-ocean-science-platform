"""Deterministic checks for the independent column and ray references."""
from collections import Counter
import math
from pathlib import Path
import tempfile
import unittest

from column_rays import compare, trace, vertical
from mirror_check import ray, receiver_check, scenarios
from path_reference import segment
from verify_casts import ROOT, integrals, reference, sources
from verify_paths import compare as compare_path


class Controls(unittest.TestCase):
    def test_unique_sources(self):
        groups = sources()
        pins = {key for rows in groups.values() for key in rows}
        self.assertEqual(len(pins), 53)
        self.assertLess(groups["nine"].items(), groups["profiles"].items())

    def test_changed_input_is_not_decoded(self):
        key, sha = next(iter(sources()["nine"].items()))
        with tempfile.TemporaryDirectory(dir=ROOT / "_build") as folder:
            (Path(folder) / Path(key).name).write_bytes(b"changed")
            with self.assertRaisesRegex(ValueError, "Changed file"):
                list(reference(Path(folder), {key: sha}, None))

    def test_different_integration_domains(self):
        column = [dict(z=10 + 10*i, i=i, sigma=25+.01*i, rho=1000, t=1) for i in range(70)]
        mld, heat = integrals(column)
        self.assertAlmostEqual(mld, 40)
        self.assertAlmostEqual(heat, 3991.86795711963*1000*690)
        del column[5]
        mld, heat = integrals(column)
        self.assertAlmostEqual(mld, 40)
        self.assertIsNone(heat)
        self.assertEqual(integrals(column[1:]), (None, None))

    def test_constant_water(self):
        column = [(i, 100*i, 1500) for i in range(11)]
        self.assertAlmostEqual(vertical(column)["one_way_s"], .66)
        endpoint, contacts, _ = trace(column, 1, 5, 250, 2000, 4)
        self.assertEqual(endpoint["stop"], "range")
        self.assertEqual(len(contacts), 1)
        self.assertAlmostEqual(contacts[0]["range_m"], 150/math.tan(math.radians(5)))
        self.assertAlmostEqual(endpoint["depth_m"], 400-2000*math.tan(math.radians(5)))
        self.assertAlmostEqual(endpoint["time_s"], 2000/(1500*math.cos(math.radians(5))))

    def test_gap_breaks_both_integrals(self):
        column = [(0, 0, 1510), (1, 50, 1500), (3, 100, 1502), (4, 1000, 1510)]
        with self.assertRaisesRegex(ValueError, "Gap"):
            vertical(column)
        end, _, _ = trace(column, 1, 8)
        self.assertEqual((end["stop"], end["vertices"]), ("gap", 1))

    def test_downward_image(self):
        result = ray(100, 20, 140, 1500, [0, 1, 3], 40, 1)
        self.assertEqual((result["launch_deg"], result["arrival_deg"]), (45, -45))
        self.assertEqual(result["contacts"][0]["range_m"], 80)
        self.assertEqual(result["reflection_db"], 3)

    def test_false_absence_is_detected(self):
        case = list(scenarios())[2]
        row = dict(kind="receiver", depth_m=50, coverage="outside_fan", arrivals=[],
                   higher_orders_possible=False, best_loss_db=None, spread_s=None)
        with self.assertRaisesRegex(ValueError, "coverage"):
            receiver_check(case, row, 50, Counter(), Counter())

    def test_reflection_sign(self):
        with self.assertRaisesRegex(ValueError, "outgoing_deg"):
            compare(dict(outgoing_deg=8), dict(outgoing_deg=-8), Counter())

    def test_knot_and_missing_interval(self):
        col = [dict(z=10*i, c=1500+i, gap=i == 2, level=i) for i in range(3)]
        self.assertEqual(segment(col, 10, True), "gap")
        self.assertEqual(segment(col, 10, False), (0, 10, 1500, .1))
        self.assertEqual(segment(col, 0, False), "coverage")

    def test_changed_path(self):
        expected = dict(stop="range", x_m=1000, z_m=80, time_s=.65, length_m=1005)
        for field, value in (("z_m", 81), ("stop", "gap"), ("time_s", float("nan"))):
            with self.subTest(field=field), self.assertRaises(ValueError):
                compare_path(dict(expected, **{field: value}), expected, Counter())


if __name__ == "__main__":
    (ROOT / "_build").mkdir(exist_ok=True)
    unittest.main()
