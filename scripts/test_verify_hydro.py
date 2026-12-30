"""Small analytical and counterexample tests. No cache, network, compiler or CLI required."""
import math
import unittest

from hydro_reference import (FIELDS, RADIUS, HydroError, Level, Site, coriolis, distance,
                             near, primary)
from hydro_regions import ENDMEMBERS, correlation, fractions, solve_two
from hydro_sections import route, vertical
from hydro_transport import height, integrate
from hydro_modes import dispersion, group_derivative, slab, solve


def level(i, pressure, anomaly=0, n2=1e-4):
    return Level(i, pressure, pressure, {k: pressure / 2 for k in FIELDS}, anomaly, n2)


def station(wmo, x, day, levels=(), qc=1):
    return Site(wmo, 1, x, 30, day, qc, list(levels))


class HydroTests(unittest.TestCase):
    def test_nonfinite_and_missing(self):
        near(None, None, 0, 'value')
        for value in (math.nan, math.inf, -math.inf, False, None):
            with self.assertRaises(HydroError):
                near(value, 0, 1, 'value')

    def test_truncated_or_wrong_format(self):
        for blob in (b'', b'CDF\x02', b'CDF\x01' + bytes(8)):
            with self.assertRaises(HydroError):
                primary(blob)

    def test_dateline_and_eligibility(self):
        self.assertAlmostEqual(distance((179, 0), (-179, 0)), RADIUS * math.pi / 90)
        a = station(1, 179, 0)
        for b, label in ((station(2, -179, 1), 'local'),
                         (station(2, -179, 1.0001), 'time_separation'),
                         (station(1, -179, .1), 'same_float'),
                         (station(2, 179, 0), 'distance'),
                         (station(2, 160, 0), 'distance'),
                         (station(2, -179, 0, qc=8), 'estimated_time')):
            self.assertEqual(route(a, b)[0], label)

    def test_vertical_endpoints_and_missing(self):
        levels = [level(5, 10), level(6, 110)]
        self.assertEqual(vertical([], 0), ('no_data', [], None))
        self.assertEqual(vertical(levels, 5), ('outside', [], None))
        self.assertEqual(vertical(levels, 110), ('sample', [6], levels[1].values))
        self.assertEqual(vertical(levels, 30), ('linear', [5, 6], {k: 15 for k in FIELDS}))
        for last in (level(7, 110), level(6, 110.01)):
            self.assertEqual(vertical([levels[0], last], 30), ('gap', [], None))

    def test_clipped_height_and_reference(self):
        levels = [level(0, 0, 1e-5), level(1, 10, 3e-5), level(2, 20, 1e-5)]
        self.assertAlmostEqual(height(levels, 5, 15), 2.5)
        self.assertAlmostEqual(height(levels, 15, 5), -2.5)
        self.assertEqual(height(levels, 7, 7), 0)
        self.assertIsNone(height(levels, 0, 21))
        self.assertIsNone(height(levels[::2], 5, 15))
        self.assertIsNone(height(levels[::2], 7, 7))
        self.assertEqual(height(levels[::2], 20, 20), 0)

    def test_transport_integrates_velocity_not_endpoints_only(self):
        class UnitDepth:
            def depth(self, lat, p):
                return p

        # At 20, 10 and 0 dbar the dynamic differences are 0, 1 and 3 m²/s².
        a = station(1, 5, 1, [level(i, i * 10) for i in range(3)])
        b = station(2, 6, 1, [level(0, 0, 3e-5), level(1, 10, 1e-5), level(2, 20, 1e-5)])
        for left, right, sign in ((a, b, 1), (b, a, -1)):
            _, layers = integrate(UnitDepth(), left, right, 20, [0, 20])
            self.assertEqual(layers[0]['intervals'], 2)
            self.assertAlmostEqual(layers[0]['left_relative_sv'], sign * 25e-6 / coriolis(30))

    def test_symmetric_covariance(self):
        positions = ((-1, 0), (1, 0))
        k = correlation(positions[0], (0, 0))
        r = correlation(*positions)
        value, sd = solve_two(positions, [1, 3], 2, [k, k])
        self.assertEqual(value, 2)
        self.assertAlmostEqual(sd**2, 4 * (1 - 2 * k**2 / (1.01 + r)))
        with self.assertRaises(HydroError):
            solve_two([positions[0]] * 2, [1, 2], 0, [.5, .5])

    def test_endmembers_edge_interior_and_outside(self):
        for i, point in enumerate(ENDMEMBERS):
            self.assertEqual(fractions(*point), [float(i == j) for j in range(3)])
        self.assertEqual(fractions(34.75, -1), [.5, .5, 0])
        self.assertEqual(fractions(35.125, 7), [.25, .25, .5])
        self.assertIsNone(fractions(36.5, 15))

    def test_slab_excludes_gaps_and_nonpositive_n2(self):
        self.assertEqual(slab([], 0, 10), ('no_data', []))
        stable = [level(0, 0), level(1, 50), level(2, 120)]
        self.assertEqual(slab(stable, 10, 110), ('ok', [(40, .01), (60, .01)]))
        self.assertEqual(slab(stable, 0, 121), ('outside', []))
        self.assertEqual(slab(stable[::2], 0, 10), ('gap', []))
        for n2 in (0, -1e-5):
            levels = [level(0, 0, n2=n2), *stable[1:]]
            self.assertEqual(slab(levels, 10, 51), ('nonpositive_n2', []))
            self.assertEqual(slab(levels, 50, 51), ('ok', [(1, .01)]))

    def test_constant_n_closed_form(self):
        for i, (c, shape) in enumerate(solve([(25, .01), (75, .01)]), 1):
            self.assertAlmostEqual(c, 1 / (math.pi * i), places=13)
            for j, value in enumerate(shape):
                self.assertAlmostEqual(value, math.sin(i * math.pi * j / 64), places=12)

    def test_mirrored_stratification(self):
        layers = [(20, .006), (45, .003), (35, .01)]
        for i, ((c, y), (d, z)) in enumerate(zip(solve(layers), solve(layers[::-1]), strict=True)):
            self.assertAlmostEqual(c, d, places=12)
            for first, second in zip(y, z[::-1], strict=True):
                self.assertAlmostEqual(first, (-1)**i * second, places=11)

    def test_dispersion_screen_and_derivative(self):
        self.assertEqual(dispersion(1.999, 100, .5, 1e-4, .01)[0], 'short_wave')
        self.assertEqual(dispersion(2, 100, .5, 1e-4, .01)[0], 'ok')
        result = dispersion(2, 100, .5, 1e-4, .001)
        self.assertEqual(result[0], 'outside_band')
        self.assertEqual(result[2:], (None,) * 4)
        self.assertAlmostEqual(group_derivative(3, 0, 1e-5), 3, places=13)
        self.assertAlmostEqual(group_derivative(3, -4, 1), 9 / 5, places=13)


if __name__ == '__main__':
    unittest.main()
