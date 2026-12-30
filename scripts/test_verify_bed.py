"""Small, local controls for the terrain replay code. No upstream data or JS build."""

from collections import Counter
import json
import math
from pathlib import Path
import struct
import unittest
from unittest.mock import patch as mock
import zlib

from bed_tiles import Surface, decode_tile, digest, fetch_range
from verify_bed import GreatCircle, grid_point, sensitivity
from verify_terrain_context import (arc_segment, check_coast, patch, samples_query, unit,
                                    validate_samples)


class ByteRanges(unittest.TestCase):
    @mock("bed_tiles.urlopen")
    def test_response_guards(self, open_url):
        answer = open_url.return_value.__enter__.return_value
        answer.url = "https://example.invalid/source.tif"
        answer.read.return_value = b"abc"
        for code, span, coding in ((200, "bytes 5-7/10", "identity"),
                                   (206, "bytes 6-8/10", "identity"),
                                   (206, "bytes 5-7/10", "gzip")):
            answer.status = code
            answer.headers = {"Content-Range": span, "Content-Encoding": coding}
            with self.assertRaises(ValueError):
                fetch_range("N90E000", 5, 3)
            answer.read.assert_not_called()
        answer.headers = {"Content-Range": "bytes 5-7/10"}
        self.assertEqual(fetch_range("N90E000", 5, 3), b"abc")
        answer.read.assert_called_once_with(4)
        answer.read.return_value = b"ab"
        with self.assertRaises(ValueError):
            fetch_range("N90E000", 5, 3)

    def test_predictor(self):
        # One scanline of 256 copies of -1.5 (big-endian BF C0 00 00).
        row = bytearray(1024)
        row[0], row[256], row[512] = 191, 1, 64
        encoded = zlib.compress(row * 256)
        self.assertEqual(decode_tile(encoded).count(-1.5), 256 * 256)
        for bad in (encoded[:-1], encoded + b"\0", zlib.compress(row * 257)):
            with self.assertRaises(ValueError):
                decode_tile(bad)

    def test_missing_and_unpinned(self):
        s = Surface(Path("unused"), False)
        with self.assertRaisesRegex(ValueError, "Unpinned"):
            s.part("N90E000", 4, 2048)
        for bad in (-99999.0, math.nan, math.inf):
            s.tile = lambda *args: [bad]
            with self.assertRaisesRegex(ValueError, "Missing"):
                s.pixel(0, 0)


class Interpolation(unittest.TestCase):
    def test_date_line_and_shore(self):
        s = Surface(Path("unused"), False)
        # The last 15-degree file ends with a short 16-column block.
        def tile(west, north, i):
            if west == 165 and i % 15 == 14:
                return [-10] * (256 * 256)
            if west == -180 and i % 15 == 0:
                return [-30] * (256 * 256)
            self.fail("Unexpected bracket")
        s.tile = tile
        for lon in (-180, 180, 540):
            counts = Counter()
            self.assertEqual(s.depth(lon, 0, seams=counts), 20)
            self.assertEqual(counts["dateline"], 1)
        s.pixel = lambda i, j: -100 if i < 0 else 0
        with self.assertRaisesRegex(ValueError, "Non-water"):
            s.depth(-180, 0, wet=True)
        with self.assertRaisesRegex(ValueError, "latitude"):
            s.depth(0, 90)

    def test_spherical_route(self):
        arc = GreatCircle((179, 0), (-179, 0))
        self.assertAlmostEqual(arc.km, 6371 * math.pi / 90)
        self.assertAlmostEqual(abs(arc.point(0.5)[0]), 180)
        self.assertAlmostEqual(grid_point(179, 0, arc.km, 0)[0], -179)
        for b in [(0, 0), (180, 0)]:
            with self.assertRaises(ValueError):
                GreatCircle((0, 0), b)

    def test_hidden_peak(self):
        arc = GreatCircle((0, 0), (1, 0))
        irregular = [100] * 33
        irregular[13] = 80
        for factor, want in ((8, 0), (32, 20)):
            result = sensitivity(arc, irregular[::32 // factor], factor, [100, 100], [100, 100])
            self.assertEqual(result["max_abs_m"], want)


class LegacyTerrain(unittest.TestCase):
    def test_closed_arc(self):
        arc = arc_segment(unit(-2, 0), unit(2, 0))
        for query_x, nearest in ((0, 0), (-3, -2), (3, 2)):
            row = dict(segments=1, segment=0, lon=nearest, lat=0, distance_km=6371 * math.pi / 180)
            check_coast(query_x, int(query_x == 0), [arc], row)
            with self.assertRaises(ValueError):
                check_coast(query_x, int(query_x == 0), [arc], dict(row, distance_km=0))

    def test_sample_identity(self):
        query = samples_query(61.375, 10.002)
        points = query["geometry"]["points"]
        self.assertAlmostEqual(points[4][0], 61 + 22 / 60)
        rows = [dict(locationId=i, value=-100, resolution=1 / 60,
                     location=dict(x=x, y=y, spatialReference=dict(wkid=4326)))
                for i, (x, y) in enumerate(points)]
        sha = digest(struct.pack(">10i", *([-100] * 10)))

        def verify(items):
            return validate_samples(json.dumps(dict(samples=items)), query, sha)

        self.assertEqual(verify(rows[::-1]), [-100] * 10)
        for bad in (rows[:-1], rows[:-1] + [rows[0]], rows[:-1] + [dict(rows[-1], value=-99)],
                    [dict(rows[0], value=-101)] + rows[1:],
                    [dict(rows[0], resolution=1 / 240)] + rows[1:],
                    [dict(rows[0], location=rows[1]["location"])] + rows[1:]):
            with self.assertRaises(ValueError):
                verify(bad)

    def test_depth_boundary(self):
        for deepest, status in ((99, "above_all_nine"), (100, "check"), (101, "check"),
                                (None, "no_valid_profile")):
            self.assertEqual(patch([-100] * 10, deepest)["status"], status)
        with self.assertRaises(ValueError):
            patch([0] + [-100] * 9, 99)


if __name__ == "__main__":
    unittest.main()
