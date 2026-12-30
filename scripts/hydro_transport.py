"""Independent common-isobar integration and a separate interpolation sensitivity check."""
from bisect import bisect_left, bisect_right
from collections import Counter
import math

from hydro_reference import (ATLANTIC, NORTH, SOUTH, adjacent, check, coriolis, csv, equal,
                             near, one, rows)
from hydro_sections import gradients, route, section, vertical

BOUNDS = ((700, (10, 50, 100, 300, 700)), (150, (10, 100, 170, 250, 500)),
          (10, (10, 100, 200, 500, 800)), (750, (200, 300, 500)))
TARGETS = ((NORTH, 700, (10, 50, 100, 300, 700, 800)),
           (SOUTH, 100, (10, 30, 50, 90, 100, 140)))


def height(levels, target, reference):
    """Integrate the anomaly from one target back to the reference on this cast alone."""
    low, high = sorted((target, reference))
    if len(levels) < 2 or low < levels[0].p or high > levels[-1].p:
        return None
    if low == high:
        idx = bisect_left(levels, low, key=lambda x: x.p)
        return 0.0 if levels[idx].p == low or adjacent(levels[idx-1], levels[idx]) else None
    # Integrate each clipped segment from its two interpolated endpoint values.
    start = bisect_right(levels, low, key=lambda x: x.p) - 1
    stop = bisect_left(levels, high, key=lambda x: x.p)
    areas = []
    for i in range(start, stop):
        a, b = levels[i], levels[i + 1]
        if not adjacent(a, b):
            return None
        left, right = max(low, a.p), min(high, b.p)
        slope = (b.anomaly - a.anomaly) / (b.p - a.p)
        v0 = a.anomaly + slope * (left - a.p)
        v1 = b.anomaly - slope * (b.p - right)
        areas.append((right - left) * (v0 + v1) * .5)
    return math.fsum(areas) * (10000 if target < reference else -10000)


def geometry(a, b):
    link, km, elapsed = route(a, b)
    check(link == 'local' and a.lat * b.lat > 0 and 5 <= abs(a.lat) < 90 and
          5 <= abs(b.lat) < 90, 'Expected a local off-equator pair.')
    return km, elapsed, coriolis((a.lat + b.lat) / 2)


def velocity(a, b, p, reference):
    km, _, f = geometry(a, b)
    x = height(a.levels, p, reference)
    y = height(b.levels, p, reference)
    return None if x is None or y is None else (y - x) / (1000 * km * f)


def pchip(runner, levels, reference, targets):
    """Insert the requested targets in SA and CT, then call GSW-C with max step 1 dbar."""
    check(all(height(levels, p, reference) is not None for p in targets),
          'Sensitivity targets cross a gap.')
    # Keep the entire continuous branch, excluding all samples beyond a break.
    levels = [x for x in levels if height(levels, x.p, reference) is not None]
    values = {x.p: (x.values['sa'], x.values['ct']) for x in levels}
    for p in targets:
        if p in values:
            continue
        j = bisect_left(levels, p, key=lambda x: x.p)
        a, b = levels[j-1], levels[j]
        u = (p - a.p) / (b.p - a.p)
        values[p] = tuple(a.values[k] + u * (b.values[k] - a.values[k]) for k in ('sa', 'ct'))
    ps = sorted(values)
    query = [(len(ps), reference), *((p, *values[p]) for p in ps)]
    heights = runner.numeric('height', query, len(ps), 1)
    return {p: value[0] for p, value in zip(ps, heights, strict=True) if p in targets}


def check_flow(output, a, b, ref, targets, errors):
    km, elapsed, f = geometry(a, b)
    speeds = []
    for result, p in zip(rows(output, 'geostrophic', len(targets)), targets, strict=True):
        for key, expected in (('first_wmo', str(a.wmo)), ('second_wmo', str(b.wmo)),
                              ('first_cycle', a.cycle), ('second_cycle', b.cycle),
                              ('reference_dbar', ref), ('pressure_dbar', p)):
            equal(result[key], expected, 'Flow identity or pressure')
        for key, expected, tolerance in (
                ('distance_km', km, 1e-7), ('time_offset_h', elapsed, 1e-8),
                ('coriolis_s_inv', f, 1e-16), ('first_lon', a.lon, 1e-10),
                ('first_lat', a.lat, 1e-10), ('second_lon', b.lon, 1e-10),
                ('second_lat', b.lat, 1e-10),
                ('first_dynamic_m2_s2', height(a.levels, p, ref), 1e-8),
                ('second_dynamic_m2_s2', height(b.levels, p, ref), 1e-8),
                ('left_relative_m_s', velocity(a, b, p, ref), 1e-10)):
            near(result[key], expected, tolerance, key, errors)
        speeds.append(result['left_relative_m_s'])
    return speeds


def flows(runner):
    errors, examples, differences, cli_differences = {}, [], [], []
    for names, ref, targets in TARGETS:
        a, b = [runner.sites[n] for n in names]
        km, hours, f = geometry(a, b)
        args = '--flow=' + csv((ref, *targets))
        direct = check_flow(runner.cli(names, args), a, b, ref, targets, errors)
        back = check_flow(runner.cli(names[::-1], args), b, a, ref, targets, errors)
        first, second = (pchip(runner, s.levels, ref, targets) for s in (a, b))
        for p, speed, reverse in zip(targets, direct, back, strict=True):
            near(reverse, -speed, 1e-12, 'reversal', errors)
            alt = (second[p] - first[p]) / (f * 1000 * km)
            differences.append(abs(velocity(a, b, p, ref) - alt))
            cli_differences.append(abs(speed - alt))
        examples.append({'stations': list(names), 'distanceKm': km, 'offsetHours': hours,
                         'referenceDbar': ref, 'targetsDbar': list(targets),
                         'leftAt10DbarMPerS': direct[0]})
    equal(len(differences), 12, 'Pressure targets')
    return {'targets': len(differences), 'pairs': examples, 'maxAbs': errors,
            'maxPchipSensitivityMPerS': max(differences),
            'maxCliVsPchipMPerS': max(cli_differences)}


def integrate(runner, a, b, ref, edges):
    """Reintegrate on each original profile for every endpoint, independent of CLI scans."""
    km, _, f = geometry(a, b)
    lo, hi = min(edges[0], ref), max(edges[-1], ref)
    pressures = {ref, *edges}
    for site in (a, b):
        pressures.update(lv.p for lv in site.levels if lo < lv.p < hi)
    ps = sorted(pressures)
    za, zb = (runner.depth(site.lat, ps) for site in (a, b))
    z = [(p + q) / 2 for p, q in zip(za, zb, strict=True)]
    speed = [velocity(a, b, p, ref) for p in ps]
    layers = []
    for left, right in zip(edges, edges[1:]):
        i, j = ps.index(left), ps.index(right)
        sv = None
        if all(v is not None for v in speed[i:j+1]):
            integral = math.fsum((z[k+1] - z[k]) * (speed[k] + speed[k+1]) / 2
                                 for k in range(i, j))
            sv = integral * km / 1000
        layers.append({'top_dbar': left, 'bottom_dbar': right, 'intervals': j-i,
                       'mean_top_m': z[i], 'mean_bottom_m': z[j],
                       'top_left_relative_m_s': speed[i], 'bottom_left_relative_m_s': speed[j],
                       'left_relative_sv': sv})
    return f, layers


def check_transport(runner, data, sites, ref, edges, errors):
    legs = rows(data, 'transport_leg', len(sites) - 1)
    volumes = []
    for i, (a, b, leg) in enumerate(zip(sites[:-1], sites[1:], legs, strict=True)):
        km, elapsed, _ = geometry(a, b)
        f, expected = integrate(runner, a, b, ref, edges)
        for key, value in (('from_station', i), ('to_station', i+1), ('first_wmo', str(a.wmo)),
                           ('second_wmo', str(b.wmo)), ('first_cycle', a.cycle),
                           ('second_cycle', b.cycle), ('reference_dbar', ref)):
            equal(leg[key], value, key)
        near(leg['leg_km'], km, 1e-7, 'leg_km', errors)
        near(leg['time_offset_h'], elapsed, 1e-8, 'time_offset_h', errors)
        near(leg['coriolis_s_inv'], f, 1e-16, 'coriolis', errors)
        for actual, expected_layer in zip(leg['layers'], expected, strict=True):
            for key, value in expected_layer.items():
                if key in ('top_dbar', 'bottom_dbar', 'intervals'):
                    equal(actual[key], value, key)
                else:
                    limit = 1e-10 if key.endswith('_m_s') else 1e-8
                    near(actual[key], value, limit, key, errors)
        valid = [x['left_relative_sv'] for x in expected if x['left_relative_sv'] is not None]
        volume = math.fsum(valid) if len(valid) == len(expected) else None
        volumes.append(volume)
        equal(leg['eligible_layers'], len(valid), 'Usable transport layers')
        equal(leg['status'], 'coverage' if volume is None else 'complete', 'Leg status')
        near(leg['left_relative_sv'], volume, 1e-8, 'legSv', errors)
    summary = one(data, 'transport_summary')
    span = 24 * (max(s.day for s in sites) - min(s.day for s in sites))
    complete = sum(v is not None for v in volumes)
    status = 'complete' if complete == len(legs) else 'incomplete'
    if status == 'complete' and span > 24:
        status = 'time_span'
    elif status == 'complete' and len({s.wmo for s in sites}) < len(sites):
        status = 'repeated_float'
    total = math.fsum(volumes) if status == 'complete' else None
    for key, value in (('reference_dbar', ref), ('bounds_dbar', list(edges)),
                       ('legs', len(legs)), ('complete_legs', complete), ('status', status)):
        equal(summary[key], value, key)
    near(summary['time_span_h'], span, 1e-8, 'spanHours', errors)
    near(summary['left_relative_sv'], total, 1e-8, 'totalSv', errors)
    return summary, legs


def check_reversal(before, after, errors):
    for a, b in zip(before, reversed(after), strict=True):
        equal((a['first_wmo'], a['second_wmo']), (b['second_wmo'], b['first_wmo']),
              'Reversed station pair')
        near(a['time_offset_h'], -b['time_offset_h'], 1e-12, 'reversedTime', errors)
        for x, y in zip(a['layers'], b['layers'], strict=True):
            for key in ('top_left_relative_m_s', 'bottom_left_relative_m_s', 'left_relative_sv'):
                near(x[key], None if y[key] is None else -y[key], 1e-10, 'reversed_' + key, errors)


def transport(runner):
    count, errors = Counter(), {}
    for names in (NORTH, SOUTH):
        for ref, bounds in BOUNDS:
            direction = []
            for order in (names, names[::-1]):
                a, b = [runner.sites[n] for n in order]
                usable = [p for p in bounds if velocity(a, b, p, ref) is not None]
                args = ['--transport=' + csv((ref, *bounds))]
                if usable:
                    args.append('--flow=' + csv((ref, *usable)))
                data = runner.cli(order, *args)
                if usable:
                    check_flow(data, a, b, ref, usable, errors)
                _, legs = check_transport(runner, data, [a, b], ref, bounds, errors)
                direction.append(legs)
                for layer in legs[0]['layers']:
                    count['missing' if layer['left_relative_sv'] is None else 'valid'] += 1
            check_reversal(*direction, errors)
    equal(count, {'valid': 34, 'missing': 22}, 'Transport coverage')
    return {'bothOrders': dict(count), 'referenceDbar': [ref for ref, _ in BOUNDS], 'maxAbs': errors}


def transects(runner):
    """Reproduce the three public examples from pinned source bytes, including empty bins."""
    examples, errors, runs = [], {}, 0
    ref, bounds = BOUNDS[0]
    for names in (ATLANTIC, NORTH, SOUTH):
        first_legs = None
        for depths in ((10, 50, 100, 200, 300, 700), (10, 50, 200, 700)):
            direction = []
            for order in (names, names[::-1]):
                runs += 1
                sites = [runner.sites[n] for n in order]
                data = runner.cli(order, '--transport=' + csv((ref, *bounds)),
                                  '--section=' + csv(depths), '--front=ct,0.005')
                cells, methods = section(data, sites, depths, errors)
                counts, _ = gradients(data, sites, depths, cells, 'ct', errors)
                summary, legs = check_transport(runner, data, sites, ref, bounds, errors)
                direction.append(legs)
                if order == names and first_legs is None:
                    first_legs = legs
                    examples.append({'stations': list(names), 'timeSpanHours': summary['time_span_h'],
                                     'totalSv': summary['left_relative_sv'], 'status': summary['status'],
                                     'frontEligibleHitUnavailable': counts, 'methods': dict(methods),
                                     'legs': [{'km': leg['leg_km'], 'hours': leg['time_offset_h'],
                                               'meanDepthAt10DbarM': leg['layers'][0]['mean_top_m'],
                                               'layersSv': [x['left_relative_sv'] for x in leg['layers']],
                                               'legSv': leg['left_relative_sv']} for leg in legs]})
                elif order == names:
                    equal(legs, first_legs, 'Separate metre and dbar controls')
            check_reversal(*direction, errors)
    # Compare at the precision of the three published transect examples.
    for example, span, valid, counts in zip(examples, (23.98, 10.55, 22.51), (18, 12, 11),
                                            ([12, 4, 0], [6, 1, 0], [5, 4, 1]), strict=True):
        near(example['timeSpanHours'], span, .005, 'Published time span')
        equal(sum(example['methods'].get(tag, 0) for tag in ('sample', 'linear')), valid,
              'Published valid depth count')
        equal(example['frontEligibleHitUnavailable'], counts, 'Published front counts')
    near(examples[0]['totalSv'], 5.59938, .000005, 'Atlantic transport')
    near(examples[1]['totalSv'], .13468, .000005, 'Northern transport')
    south = examples[2]
    check(south['totalSv'] is None and south['legs'][0]['layersSv'][:3] == [None] * 3
          and south['methods'].get('gap') == 1, 'The southern gap must be explicit.')
    near(south['legs'][0]['layersSv'][-1], .94851, .000005, 'Southern covered layer')
    equal(vertical(runner.sites[SOUTH[1]].levels, 200)[0], 'gap', 'Southern 200 m gap')
    return {'runs': runs, 'referenceDbar': ref, 'boundsDbar': list(bounds),
            'displayDepthsM': [10, 50, 100, 200, 300, 700], 'examples': examples, 'maxAbs': errors}
