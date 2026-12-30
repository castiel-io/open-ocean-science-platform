"""Column diagnostics and two independent evaluations of a depth window."""
from bisect import bisect_left, bisect_right
from itertools import product
import math
from typing import NamedTuple

from column_inputs import require

# Zero is the nominal sample. 1..4 are the four sign pairs (SP, in-situ temperature).
SIGNS = ((0, 0), *product((-1, 1), repeat=2))
CORNERS = tuple(product(range(1, 5), repeat=2))
WIDTHS = (20, 50)
PEAKS = {'steepest': 'ct_c_per_m', 'salinity_gradient': 'sa_g_kg_per_m',
         'density_gradient': 'sigma0_kg_m3_per_m', 'strongest': 'n2'}
STATE = ('sa_g_kg', 'ct_c', 'rho_kg_m3', 'speed_m_s', 'depth_m', 'sigma0_kg_m3')
LIMITS = ('sa_from_sp', 'ct_from_t', 'rho', 'sound_speed', 'z_from_p', 'sigma0')


class Layer(NamedTuple):
    top_level: int
    bottom_level: int
    top_m: float
    bottom_m: float
    mid_dbar: float
    ct_c_per_m: float
    sa_g_kg_per_m: float
    sigma0_kg_m3_per_m: float
    n2: float
    thermal: float
    haline: float
    pressure_overlap: bool
    speed_per_s: float

    def slopes(self):
        return (self.ct_c_per_m, self.sa_g_kg_per_m, self.sigma0_kg_m3_per_m,
                self.n2, self.speed_per_s)


def compare(actual, expected, tolerance, name, maxima=None):
    error = abs(actual - expected)
    require(math.isfinite(error) and error <= tolerance, name + ' outside tolerance.')
    if maxima is not None:
        maxima[name] = max(maxima.get(name, 0.0), error)


def between(a, b):
    """A gap is ineligible. Incorrect ordering invalidates the cast."""
    require(b['level'] > a['level'] and b['p_dbar'] > a['p_dbar'] and
            b['depth_m'] > a['depth_m'], 'Non-increasing profile.')
    return b['level'] == a['level'] + 1 and b['depth_m'] - a['depth_m'] <= 100


def pressure_overlap(a, b):
    step = b['p_dbar'] - a['p_dbar']
    require(math.isfinite(step) and step > 0 and all(0 <= x['p_error'] < 99999 for x in (a, b)),
            'Invalid pressure uncertainty.')
    return step <= a['p_error'] + b['p_error']


def mixed_layer(rows):
    """First upward sigma-0 threshold crossing below the 10 m reference."""
    if not rows or rows[0]['depth_m'] > 10:
        return None
    target = None
    for a, b in zip(rows, rows[1:]):
        top, end = a['depth_m'], b['depth_m']
        if end <= 10:
            continue
        if not between(a, b):
            return None
        left, right = a['sigma0_kg_m3'], b['sigma0_kg_m3']
        if target is None:
            target = left + (right - left) * (10 - top) / (end - top) + .03
        if left < target <= right:
            return top + (target - left) * (end - top) / (right - left)
    return None


def n2_terms(pair, ref):
    """Independently assemble the thermal and haline terms from midpoint properties."""
    _, p0, sa0, ct0, p1, sa1, ct1 = pair
    n2, pm, g0, g1, v, alpha, beta, _ = ref
    require(p1 > p0 and v > 0 and pm == (p0 + p1) / 2, 'Invalid midpoint or pressure step.')
    scale = ((g0 + g1) / 2) ** 2 / (v * (p1 - p0) * 10_000)
    return -scale * alpha * (ct1 - ct0), scale * beta * (sa1 - sa0)


def validate_pair(pair, ref, moon, limits, maxima):
    require(len(ref) == 8 and len(moon) == 6 and
            all(math.isfinite(x) and abs(x) < 1e10 for x in (*pair, *ref, *moon)),
            'Invalid layer results.')
    require(ref[7] == 1, 'Midpoint outside the GSW validity funnel.')
    thermal, haline = n2_terms(pair, ref)
    require(moon[1] > moon[0] >= 0, 'Non-increasing layer depths.')
    compare(moon[2], ref[1], 0, 'midpointDbar', maxima)
    for label, actual, expected in (
        ('thermal', moon[3], thermal), ('haline', moon[4], haline),
        ('n2', moon[5], ref[0]), ('componentSum', thermal + haline, ref[0]),
        ('moonSum', moon[3] + moon[4], moon[5])
    ):
        compare(actual, expected, limits['n2'], label, maxima)
    require((moon[5] > 0) == (ref[0] > 0) and (moon[5] < 0) == (ref[0] < 0),
            'A buoyancy frequency sign changed.')
    return thermal, haline


def layer(a, b, pm, n2, terms):
    require(between(a, b), 'Cannot bridge a missing or coarse interval.')
    dz = b['depth_m'] - a['depth_m']

    def gradient(k):
        return (b[k] - a[k]) / dz

    return Layer(a['level'], b['level'], a['depth_m'], b['depth_m'], pm,
                 gradient('ct_c'), gradient('sa_g_kg'), gradient('sigma0_kg_m3'), n2,
                 *terms, pressure_overlap(a, b), gradient('speed_m_s'))


def maximum(items, metric):
    # Use a strict improvement so an equal score preserves the shallowest interval.
    best, score = None, 0.0
    for item in items:
        value = getattr(item, metric)
        candidate = value if metric in ('sigma0_kg_m3_per_m', 'n2') else abs(value)
        if candidate > score:
            best, score = item, candidate
    return best


def check_slope(actual, reference, dx, state_key, limits, label, maxima=None):
    # Bound the ratio of two differences with independent errors at both endpoints.
    e = 2 * limits['z_from_p']
    require(dx > e, 'Depth spacing smaller than the numerical tolerance.')
    tolerance = (2 * limits[state_key] + abs(reference) * e) / (dx - e)
    compare(actual, reference, tolerance, label, maxima)


def verify_peaks(items, report, limits):
    expected = (len(items), sum(x.n2 < 0 for x in items), sum(x.pressure_overlap for x in items))
    require(tuple(report[k] for k in ('intervals', 'negative', 'pressure_overlap')) == expected,
            'Profile counts differ from the public science output.')
    for key, metric in PEAKS.items():
        best, cli = maximum(items, metric), report[key]
        if best is None:
            require(cli is None, 'Unexpected peak in the public science output.')
            continue
        require(cli is not None and cli['top_level'] == best.top_level and
                cli['bottom_level'] == best.bottom_level and
                cli['pressure_overlap'] is best.pressure_overlap,
                'Peak identity or pressure flag changed.')
        for field in ('thermal', 'haline', 'n2'):
            compare(cli[field], getattr(best, field), limits['n2'], field)
        for field in ('top_m', 'bottom_m'):
            compare(cli[field], getattr(best, field), limits['z_from_p'], field)
        compare(cli['mid_dbar'], best.mid_dbar, 0, 'peakMidpoint')
        for field, reference in zip(list(PEAKS.values())[:3], ('ct_from_t', 'sa_from_sp', 'sigma0')):
            check_slope(cli[field], getattr(best, field), best.bottom_m - best.top_m,
                        reference, limits, field)


def window(items, left, width):
    """Overlap-weighted local slopes. A partial intersection still tests the full spacing."""
    require(math.isfinite(left) and left >= 0 and math.isfinite(width) and width > 0,
            'Invalid window.')
    end = left + width
    if not items or left < items[0].top_m or end > items[-1].bottom_m:
        return 'edge', None
    contributing = []
    cursor = left
    previous = None
    for item in items:
        if item.bottom_m <= left:
            continue
        if item.top_m >= end:
            break
        start, stop = max(left, item.top_m), min(end, item.bottom_m)
        if start != cursor or (previous is not None and previous != item.top_level):
            return 'gap', None
        if item.bottom_m - item.top_m > width:
            return 'coarse', None
        require(stop > start, 'Invalid window overlap.')
        contributing.append((stop - start, item.slopes()))
        cursor, previous = stop, item.bottom_level
    if cursor != end:
        return 'gap', None
    return 'included', tuple(math.fsum(dz * slopes[k] for dz, slopes in contributing) / width
                             for k in range(5))


def window_control(rows, layers):
    """Independently use interpolated endpoint differences and a cumulative integral for N²."""
    depth = [r['depth_m'] for r in rows]
    require(len(rows) == len(layers) + 1, 'Control requires a continuous profile.')
    integrals = [0.0]
    for a, b, span in zip(rows[:-1], rows[1:], layers, strict=True):
        require(between(a, b) and (span.top_level, span.bottom_level) == (a['level'], b['level']),
                'Control cannot cross a missing level.')
        integrals.append(integrals[-1] + span.n2 * (b['depth_m'] - a['depth_m']))

    def evaluate(left, width):
        right = left + width
        i, j = bisect_right(depth, left) - 1, bisect_left(depth, right)
        if i < 0 or j >= len(depth):
            return 'edge', None
        if any(depth[k + 1] - depth[k] > width for k in range(i, j)):
            return 'coarse', None

        def interpolate(key, k, at):
            x, y = rows[k][key], rows[k + 1][key]
            return x + (y - x) * (at - depth[k]) / (depth[k + 1] - depth[k])

        def slope(key):
            return (interpolate(key, j - 1, right) - interpolate(key, i, left)) / width

        a = integrals[i] + (left - depth[i]) * layers[i].n2
        b = integrals[j] - (depth[j] - right) * layers[j - 1].n2
        return 'included', (slope('ct_c'), slope('sa_g_kg'), slope('sigma0_kg_m3'),
                            (b - a) / width, slope('speed_m_s'))

    return evaluate


def sensitivity(signals):
    require(len(signals) == len(CORNERS) and all(math.isfinite(x) for x in signals),
            'Missing or non-finite perturbation.')
    shared = [value for value, (a, b) in zip(signals, CORNERS, strict=True) if a == b]
    return max(shared) < 0, max(signals) > 0
