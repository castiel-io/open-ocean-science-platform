"""Small deterministic controls. No downloads, data files or compiler required."""
import math
import unittest

from column_inputs import CheckError, adjusted_fields, check_adjusted, standards
from column_checks import (CORNERS, Layer, between, check_slope, layer, maximum, mixed_layer, n2_terms,
                           pressure_overlap, sensitivity, validate_pair, window, window_control)
from verify_columns import point_inputs, requests


def sample(i, z, ct=10.0, sigma=26.0):
    return dict(level=i, depth_m=z, p_dbar=z, p_error=2.0, sp=35.0, sp_error=.1,
                t90_c=ct, t_error=.25, ct_c=ct, sa_g_kg=35.2, sigma0_kg_m3=sigma,
                speed_m_s=1500 + ct)


def interval(i, start, end, value=1.0, n2=1.0):
    return Layer(i, i + 1, start, end, (start + end) / 2, value, value, value,
                 n2, n2, 0.0, False, value)


class Observations(unittest.TestCase):
    def test_raw_errors_and_qc(self):
        row = sample(0, 5)
        expected = (5, 10, 35, 2, .25, .1, 49, 49, 49)
        check_adjusted(row, expected)
        for k in ('p_error', 't_error', 'sp_error'):
            with self.assertRaises(CheckError):
                check_adjusted({**row, k: 0.0}, expected)
        with self.assertRaises(CheckError):
            check_adjusted(row, expected[:-1] + (50,))
        for bad in (b'CDF\x02', b'CDF\x01', b'CDF\x01' + bytes(8) + b'\xff' * 4):
            with self.assertRaises(CheckError):
                adjusted_fields(bad)

    def test_reference_mask_and_cast_boundaries(self):
        def field(name, values):
            return name + '[' + str(len(values)) + '] = {' + ','.join(map(str, values)) + '}'

        limits = ('sa_from_sp', 'ct_from_t', 'rho', 'sound_speed', 'z_from_p', 'sigma0',
                  'n2', 'p_mid_n2')
        base = '\n'.join('#define ' + code + '_ca 1e-12' for code in limits)
        levels = list(range(45)) * 2 + list(range(8)) + [9e90] * 37
        mid = [v + .5 for v in range(44)] * 2 + [v + .5 for v in range(7)] + [9e90] * 37
        base += '\n' + field('lat_cast', [10, 20, 30])
        base += '\n' + '\n'.join(field(k, levels) for k in ('p', 'sa', 'ct'))
        base += '\n' + field('p_mid_n2', mid)
        pairs, _, _ = standards(base + '\n' + field('n2', mid))
        self.assertEqual([pairs[i][0] for i in (43, 44, 87, 88, 94)], [10, 20, 20, 30, 30])
        self.assertTrue(all(p[4] - p[1] == 1 for p in pairs))
        with self.assertRaises(CheckError):
            standards(base + '\n' + field('n2', [9e90] + mid[1:]))


class Layers(unittest.TestCase):
    def test_level_gap_depth_limit_and_order(self):
        a, b = sample(1, 10), sample(2, 110)
        self.assertTrue(between(a, b))
        self.assertFalse(between(a, sample(3, 110)))
        self.assertFalse(between(a, sample(2, 110.01)))
        for bad in ({**b, 'p_dbar': 10}, {**b, 'level': 1}, {**b, 'depth_m': math.nan}):
            with self.assertRaises(CheckError):
                between(a, bad)
        with self.assertRaises(CheckError):
            layer(a, sample(3, 110), 60, 1, (1, 0))

    def test_pressure_equality_is_overlap(self):
        a = sample(0, 10)
        self.assertTrue(pressure_overlap(a, sample(1, 14)))
        self.assertTrue(pressure_overlap(a, sample(1, 13.999)))
        self.assertFalse(pressure_overlap(a, sample(1, 14.001)))
        for error in (-.1, 99999, math.nan):
            with self.assertRaises(CheckError):
                pressure_overlap(a, {**sample(1, 14), 'p_error': error})

    def test_interpolated_reference_and_threshold(self):
        rows = [sample(0, 0, sigma=25), sample(1, 20, sigma=25.02), sample(2, 40, sigma=25.06)]
        self.assertAlmostEqual(mixed_layer(rows), 30)
        self.assertIsNone(mixed_layer(rows[1:]))
        self.assertIsNone(mixed_layer([rows[0], rows[2]]))

    def test_gradient_tolerance_accounts_for_both_endpoints(self):
        bounds = {'z_from_p': 1e-8, 'ct_from_t': 1e-9}
        check_slope(-.5 + 1e-9, -.5, 2, 'ct_from_t', bounds, 'temperature')
        with self.assertRaises(CheckError):
            check_slope(.5, -.5, 2, 'ct_from_t', bounds, 'temperature')
        with self.assertRaises(CheckError):
            check_slope(.5, .5, 1e-8, 'ct_from_t', bounds, 'temperature')

    def test_signed_peak_ties_and_absent_positive_peak(self):
        a, b = interval(0, 0, 5, -3, -1), interval(1, 5, 10, 3, 0)
        self.assertIs(maximum([a, b], 'ct_c_per_m'), a)
        self.assertIs(maximum([a, b], 'sigma0_kg_m3_per_m'), b)
        self.assertIsNone(maximum([a, b], 'n2'))
        self.assertIsNone(maximum([a], 'sigma0_kg_m3_per_m'))

    def test_sign_pressure_units_and_invalid_fields(self):
        pair = [30, 10, 35, 15, 12, 35.5, 14]
        # g = 10, v = 1, dp = 2 dbar, alpha = beta = 0.1
        ref = [.00075, 11, 10, 10, 1, .1, .1, 1]
        moon = [9, 11, 11, .0005, .00025, .00075]
        self.assertEqual(n2_terms(pair, ref), (.0005, .00025))
        validate_pair(pair, ref, moon, {'n2': 1e-14}, {})
        for index, value in ((0, 12), (2, 10), (3, -.0005), (4, .25), (5, math.nan)):
            bad = moon.copy()
            bad[index] = value
            with self.assertRaises(CheckError):
                validate_pair(pair, ref, bad, {'n2': 1e-14}, {})
        with self.assertRaises(CheckError):
            validate_pair(pair, ref[:-1] + [0], moon, {'n2': 1e-14}, {})


class Windows(unittest.TestCase):
    def test_partial_intersections_use_actual_thickness(self):
        spans = [interval(0, 0, 4, 1, 2), interval(1, 4, 10, 3, 4)]
        rows = [sample(0, 0, 0), sample(1, 4, 4), sample(2, 10, 22)]
        status, metrics = window(spans, 2, 8)
        self.assertEqual(status, 'included')
        self.assertEqual((metrics[0], metrics[3]), (2.5, 3.5))
        _, control = window_control(rows, spans)(2, 8)
        self.assertEqual((control[0], control[3]), (2.5, 3.5))

    def test_coarse_only_if_positive_contribution(self):
        spans = [interval(0, 0, 11), interval(1, 11, 21)]
        self.assertEqual(window(spans, 10, 10), ('coarse', None))
        self.assertEqual(window(spans, 11, 10)[0], 'included')
        self.assertEqual(window(spans, 12, 10), ('edge', None))

    def test_no_crossing_a_gap_or_missing_sample(self):
        first = interval(0, 0, 5)
        for second in (interval(1, 6, 10), interval(2, 5, 10)):
            self.assertEqual(window([first, second], 0, 10), ('gap', None))
        for bad in (0, -1, math.nan):
            with self.assertRaises(CheckError):
                window([first], 0, bad)


class Perturbations(unittest.TestCase):
    def test_four_corners_per_endpoint_and_fixed_pressure(self):
        casts = {'a': ({'lat': 50, 'lon': 20}, [sample(0, 5), sample(1, 11)], {})}
        points, _ = point_inputs(casts)
        self.assertEqual(len(points), 10)
        self.assertEqual({p[:2] for p in points[1:5]}, {
            (34.9, 9.75), (34.9, 10.25), (35.1, 9.75), (35.1, 10.25)})
        self.assertEqual([p[2] for p in points], [5] * 5 + [11] * 5)
        pairs, _ = requests(casts, points, [])
        self.assertEqual(len(set(pairs)), 17)
        self.assertTrue(all((p[1], p[4]) == (5, 11) for p in pairs))

    def test_common_signs_are_a_subset_and_zero_is_not_positive(self):
        self.assertEqual(sensitivity([-1 if a == b else 1 for a, b in CORNERS]), (True, True))
        self.assertEqual(sensitivity([-1] * 16), (True, False))
        self.assertEqual(sensitivity([0] * 16), (False, False))
        for bad in ([-1] * 15, [-1] * 15 + [math.nan]):
            with self.assertRaises(CheckError):
                sensitivity(bad)


if __name__ == '__main__':
    unittest.main()
