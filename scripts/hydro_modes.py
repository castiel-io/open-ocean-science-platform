"""Check wave speeds, shapes, band limits and dispersion on the seven public casts."""
from collections import Counter
from decimal import Decimal, localcontext
import math

from hydro_reference import SEVEN, adjacent, check, coriolis, csv, equal, near, rows

WINDOWS = ((200, 400), (140, 260), (20, 150), (0, 100))
KM = (0.01, 1, 3, 5, 10, 50, 100, 1000)


def slab(levels, top, bottom):
    if not levels:
        return 'no_data', []
    if len(levels) < 2 or top < levels[0].z or bottom > levels[-1].z:
        return 'outside', []
    layers = []
    for a, b in zip(levels, levels[1:]):
        thickness = min(bottom, b.z) - max(top, a.z)
        if thickness <= 0:
            continue
        if not adjacent(a, b):
            return 'gap', []
        if a.n2 <= 0:
            return 'nonpositive_n2', []
        layers.append((thickness, math.sqrt(a.n2)))
    near(math.fsum(h for h, _ in layers), bottom - top, 1e-9, 'Total thickness')
    return 'ok', layers


def transfer(layers, inverse_speed, depth=math.inf, count_nodes=False):
    """Propagate displacement and its derivative by exact 2x2 layer matrices."""
    y, slope, nodes = 0.0, 1.0, 0
    for thickness, n in layers:
        h = min(thickness, depth)
        if h <= 0:
            break
        q = inverse_speed * n
        c, s = math.cos(q * h), math.sin(q * h)
        if count_nodes:
            # Count zero crossings strictly after the start of each individual layer.
            phase = math.atan2(y * q, slope) / math.pi
            nodes += math.floor(phase + q * h / math.pi) - math.floor(phase)
        y, slope = c * y + s * slope / q, c * slope - q * s * y
        depth -= h
    return nodes if count_nodes else y


def solve(layers, count=3):
    """Bracket zeros of terminal displacement and certify order by node counts."""
    height = math.fsum(h for h, _ in layers)
    step = math.pi / (64 * height * max(n for _, n in layers))
    left, value = 0.0, height
    solutions = []
    for tick in range(1, 10001):
        right = tick * step
        terminal = transfer(layers, right)
        # A zero at exactly one sampling point belongs to the interval on its left.
        if value != 0 and value * terminal <= 0:
            lo, hi = left, right
            for _ in range(60):
                middle = (lo + hi) / 2
                if value * transfer(layers, middle) <= 0:
                    hi = middle
                else:
                    lo = middle
            root = (lo + hi) / 2
            for offset, extra in ((-1e-7, 0), (1e-7, 1)):
                equal(transfer(layers, root * (1 + offset), count_nodes=True),
                      len(solutions) + extra, 'Mode node count')
            shape = [transfer(layers, root, height * i / 64) for i in range(65)]
            norm = max(map(abs, shape))
            check(norm > 0 and abs(shape[-1]) <= 1e-10 * norm, 'Invalid mode residual.')
            solutions.append((1 / root, [x / norm for x in shape]))
            if len(solutions) == count:
                return solutions
        left, value = right, terminal
    check(False, 'Failed to bracket all requested eigenvalues.')


def group_derivative(c, f, k):
    """Five-point derivative of positive angular frequency with a relative step."""
    with localcontext() as ctx:
        ctx.prec = 42
        speed, rotation, wave = map(Decimal.from_float, (float(c), float(f), float(k)))
        step = wave / 10000

        def omega(j):
            return (rotation ** 2 + (speed * (wave + j * step)) ** 2).sqrt()

        return float((omega(-2) - 8 * omega(-1) + 8 * omega(1) - omega(2)) / (12 * step))


def dispersion(km, height, c, f, nmin):
    metres = 1000 * km
    k = math.tau / metres
    omega = math.sqrt(f * f + (c * k) ** 2)
    if metres < 20 * height:
        status = 'short_wave'
    elif not abs(f) < omega < nmin:
        status = 'outside_band'
    else:
        return 'ok', k, omega, math.tau / (3600 * omega), omega / k, group_derivative(c, f, k)
    return status, k, None, None, None, None


def verify_modes(runner):
    statuses, spectra = Counter(), Counter()
    maxima, mode_count = {}, 0
    for top, bottom in WINDOWS:
        arg = '--modes=' + csv((top, bottom, 3))
        plain = rows(runner.cli(SEVEN, arg), 'internal_waves', len(SEVEN))
        with_k = rows(runner.cli(SEVEN, arg, '--wavelength=' + csv(KM)), 'internal_waves', len(SEVEN))
        for key, row, basic in zip(SEVEN, with_k, plain, strict=True):
            without_k = [dict((k, v) for k, v in m.items() if k != 'dispersion') for m in row['modes']]
            equal(row | {'modes': without_k}, basic, 'Adding wavelengths changed modes')
            site = runner.sites[key]
            status, layers = slab(site.levels, top, bottom)
            statuses[status] += 1
            equal((row['wmo'], row['cycle'], row['profile'], row['status'], row['layers']),
                  (str(key), site.cycle, 0, status, len(layers)), 'Mode profile and classification')
            equal((row['top_m'], row['bottom_m'], row['step_m']),
                  (top, bottom, (bottom - top) / 64), 'Mode window')
            near(row['latitude'], site.lat, 1e-12, 'Latitude')
            f = abs(coriolis(site.lat)) if layers else None
            low = min((n for h, n in layers), default=None)
            high = max((n for h, n in layers), default=None)
            band = (f, low) if layers and low > f else (None, None)
            for name, ref in zip(('abs_f_rad_s', 'min_n_rad_s', 'max_n_rad_s',
                                  'common_lower_rad_s', 'common_upper_rad_s'),
                                 (f, low, high, *band), strict=True):
                near(row[name], ref, 1e-12, name, maxima)
            expected = solve(layers) if layers else []
            equal(len(row['modes']), len(expected), 'Solved mode count')
            for i, (mode, (c, shape)) in enumerate(zip(row['modes'], expected, strict=True), 1):
                mode_count += 1
                equal(mode['order'], i, 'Mode order')
                near(mode['speed_m_s'], c, 1e-9, 'speed_m_s', maxima)
                equal(len(mode['displacement']), 65, 'Shape length')
                for actual, ref in zip(mode['displacement'], shape, strict=True):
                    near(actual, ref, 1e-8, 'displacement', maxima)
                equal(len(mode['dispersion']), len(KM), 'Wavelength count')
                for km, item in zip(KM, mode['dispersion'], strict=True):
                    label, *values = dispersion(km, bottom - top, c, f, low)
                    equal((item['wavelength_km'], item['status']), (km, label), 'Wave screen')
                    spectra[label] += 1
                    for name, tolerance, ref in zip(
                            ('k_rad_m', 'omega_rad_s', 'period_h', 'phase_m_s', 'group_m_s'),
                            (1e-14, 1e-12, 1e-8, 1e-9, 4e-12), values, strict=True):
                        near(item[name], ref, tolerance, name, maxima)
    equal(dict(statuses), dict(ok=8, nonpositive_n2=9, no_data=4, gap=1, outside=6), 'Window counts')
    equal(mode_count, 24, 'Mode total')
    equal(dict(spectra), dict(ok=138, short_wave=54), 'Dispersion counts')
    return dict(windows=statuses, modes=mode_count, dispersion=spectra, max_abs=maxima)
