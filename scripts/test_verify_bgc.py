"""Offline negative controls for the reference and comparison, with synthetic inputs."""

from math import exp, log
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from bgc_chem import screen, unique_by_pressure
from bgc_io import Classic, Hdf
from bgc_light import light_at, light_result
from bgc_profiles import compare_cycles, ecology, sections, structure
from verify_bgc import Comparison, stage


def level(i, z, q, chlorophyll=1.0):
    return dict(index=i, depth_m=z, oxygen_mg_l=q, ct_c=25 - z / 2, sigma0_kg_m3=24 + z / 8,
                mg_m3=chlorophyll, error_mg_m3=0.01, hypoxic=q < 2)


def cruise(cycle, rows):
    return dict(wmo="synthetic", cycle=cycle, juld=10 * cycle, direction="A",
                lat=0, lon=0, levels=rows, rejected=[])


class Controls(unittest.TestCase):
    def test_missing_or_changed_inputs(self):
        with TemporaryDirectory() as tmp, patch("verify_bgc.urlopen") as network:
            cache = Path(tmp)
            expected = {"sample.nc": ("https://example.invalid/", "0" * 64)}
            with self.assertRaisesRegex(ValueError, "Missing"):
                stage(cache, expected, False)
            (cache / "sample.nc").write_bytes(b"new revision")
            with self.assertRaisesRegex(ValueError, "does not match"):
                stage(cache, expected, True)
            network.assert_not_called()
            self.assertEqual((cache / "sample.nc").read_bytes(), b"new revision")

    def test_failed_fetch_does_not_create_a_snapshot(self):
        with TemporaryDirectory() as tmp, patch("verify_bgc.urlopen") as network:
            response = network.return_value.__enter__.return_value
            response.url = "https://example.invalid/"
            response.read.return_value = b"not the pinned bytes"
            with self.assertRaisesRegex(ValueError, "changed"):
                stage(Path(tmp), {"sample.nc": (response.url, "0" * 64)}, True)
            self.assertFalse((Path(tmp) / "sample.nc").exists())

    def test_unknown_containers(self):
        for reader in (Classic, Hdf):
            with self.assertRaises(ValueError):
                reader(b"not a profile")

    def test_numeric_and_structural_corruption(self):
        expected = dict(count=2, flagged=False, x=0.125, depth_m=4.0, end=None, ids=[2, 4])
        cmp = Comparison().compare
        for change in (dict(count=True), dict(flagged=0), dict(x=float("nan")),
                       dict(x=float("inf")), dict(depth_m=4.01), dict(end=0.0),
                       dict(ids=[4, 2]), dict(ids=[2]), dict(ids=[2, 4, 6])):
            with self.subTest(change=change), self.assertRaises(ValueError):
                cmp(expected, dict(expected, **change))
        with self.assertRaises(ValueError):
            cmp(expected, {})

    def test_no_connection_across_rejection(self):
        rows = [level(0, 0, 4), level(2, 4, 0), level(3, 8, 4)]
        self.assertEqual(len(sections(rows, [], 4)), 1)
        self.assertEqual(len(sections(rows, [], 3.99)), 3)
        runs = sections(rows, [{"index": 1}], 4)
        self.assertEqual([len(r) for r in runs], [1, 2])
        self.assertIsNone(structure(runs[0], 2)["thermocline"])
        layer = structure(runs[1], 2)["layers"][0]
        self.assertIsNone(layer["top_m"])
        self.assertIsNone(layer["thickness_m"])
        self.assertEqual(layer["bottom_m"], 6)

    def test_equal_threshold_and_tied_gradients(self):
        rows = [level(0, 0, 2), level(1, 4, 1), level(2, 8, 3)]
        result = structure(rows, 2)
        self.assertEqual(result["layers"][0]["first"]["index"], 1)
        self.assertEqual(result["layers"][0]["thickness_m"], 6)
        self.assertEqual(result["thermocline"]["upper_index"], 0)
        self.assertEqual(result["pycnocline"]["upper_index"], 0)

    def test_integral_and_peak_tie(self):
        run = [level(0, 0, 3, 1), level(1, 2, 2, 2), level(2, 7, 1, 2)]
        result = ecology(run, 2)
        self.assertEqual(result["integral_mg_m2"], 13)
        self.assertEqual(result["index"], 1)
        self.assertFalse(result["edge"])
        self.assertIsNone(ecology(run[:1], 2)["integral_mg_m2"])

    def test_depth_weight_not_row_weight(self):
        a = cruise(1, [level(0, 0, 0), level(1, 10, 0)])
        b = cruise(2, [level(0, 0, 0), level(1, 1, 0), level(2, 10, 10)])
        summary = compare_cycles(a, b, 10, 2)
        self.assertAlmostEqual(summary["mean_delta_mg_l"], 4.5)
        self.assertEqual(summary["spans"][0]["rows"][1]["earlier"]["lower"], 1)
        self.assertIsNone(compare_cycles(a, b, 5, 2)["mean_delta_mg_l"])
        with self.assertRaises(ValueError):
            compare_cycles(a, a, 10, 2)

    def test_log_light_and_broken_coverage(self):
        par = [(i, 100 * exp(-0.2 * i), False) for i in range(30)]
        curves = dict(par=par, chla=[(8, 1.0, False)])
        analysis = light_result(({}, curves), 10, 5)["analysis"]
        self.assertAlmostEqual(analysis["one_percent_m"], log(100) / 0.2)
        self.assertAlmostEqual(light_at(par, 7.5), 100 * exp(-1.5))
        par[14] = (*par[14][:2], True)
        self.assertIsNone(light_at(par, 13.5))
        self.assertEqual(light_result(({}, curves), 10, 5)["analysis"]["status"], "gap")

    def test_pressure_is_neither_rounded_nor_duplicated(self):
        self.assertEqual(len(unique_by_pressure([(1.001, 1), (1.002, 2)])), 2)
        with self.assertRaises(ValueError):
            unique_by_pressure([(1.0, 1), (1.0, 2)])

    def test_ph_pattern_needs_variation_and_pairs(self):
        valid = [(1 + i / 10, i) for i in range(5)]
        self.assertEqual(screen(valid)["status"], "suspect_nitrate_formula")
        self.assertEqual(screen(valid + [(0.01, 6)])["status"], "partial_match")
        self.assertEqual(screen([(0.01, i) for i in range(6)])["status"], "no_pattern")
        self.assertEqual(screen(valid[:4])["status"], "insufficient")
        self.assertEqual(screen([(1.5, 5)] * 20)["status"], "insufficient")
        self.assertNotIn("max_abs_residual", screen([]))


if __name__ == "__main__":
    unittest.main()
