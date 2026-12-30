"""Independent depth interpolation, adjacent differences and between-station controls."""
from bisect import bisect_left
from collections import Counter
import math

from hydro_reference import FIELDS, FIVE, adjacent, check, csv, distance, equal, near, one, rows

DEPTHS = (0, 10, 50, 100, 200, 500, 700, 900, 1200, 2000)
THRESHOLD = {'ct': .005, 'sa': .0005, 'rho': .001, 'sigma0': .001}
FRACTIONS = (.25, .5, .75)
SIGMA = dict(zip(FIVE, (.1, .2, .3, .4, .5), strict=True))


def vertical(levels, depth):
    if not levels:
        return 'no_data', [], None
    i = bisect_left(levels, depth, key=lambda x: x.z)
    if i < len(levels) and levels[i].z == depth:
        return 'sample', [levels[i].index], levels[i].values
    if i in (0, len(levels)):
        return 'outside', [], None
    a, b = levels[i - 1], levels[i]
    if not adjacent(a, b):
        return 'gap', [], None
    values = {field: ((b.z - depth) * a.values[field] + (depth - a.z) * b.values[field]) /
              (b.z - a.z) for field in FIELDS}
    return 'linear', [a.index, b.index], values


def route(a, b):
    km, hours = distance(a.position, b.position), 24 * (b.day - a.day)
    if a.wmo == b.wmo:
        status = 'same_float'
    elif a.time_qc != 1 or b.time_qc != 1:
        status = 'estimated_time'
    elif abs(hours) > 24:
        status = 'time_separation'
    elif not 1 <= km <= 500:
        status = 'distance'
    else:
        status = 'local'
    return status, km, hours


def section(data, sites, depths, errors):
    stations = rows(data, 'section_station', len(sites))
    cells, methods, total = [], Counter(), 0.0
    for i, (site, station) in enumerate(zip(sites, stations, strict=True)):
        for key, value in (('station', i), ('wmo', str(site.wmo)), ('cycle', site.cycle),
                           ('profile', 0), ('direction', 'A'), ('time_qc', site.time_qc),
                           ('position_qc', 1),
                           ('status', 'included' if site.levels else 'no_eligible_data')):
            equal(station[key], value, key)
        link, length, hours = route(sites[i-1], site) if i else ('start', None, None)
        total += length or 0
        equal(station['link'], link, 'Section link')
        for key, value, tolerance in (('lon', site.lon, 1e-10), ('lat', site.lat, 1e-10),
                                      ('juld', site.day, 1e-10), ('distance_km', total, 1e-7),
                                      ('leg_km', length, 1e-7), ('time_offset_h', hours, 1e-8)):
            near(station[key], value, tolerance, key, errors)
        column = []
        for d, actual in zip(depths, station['levels'], strict=True):
            method, source, properties = vertical(site.levels, d)
            equal(actual['depth_m'], d, 'Section depth')
            equal(actual['method'], method, 'Vertical method')
            equal(actual['source_levels'], source, 'Original sample indices')
            methods[method] += 1
            for field, key in FIELDS.items():
                expected = properties[field] if properties else None
                near(actual[key], expected, 1e-8, key, errors)
            column.append(properties)
        cells.append(column)
    return cells, methods


def gradients(data, sites, depths, cells, field, errors):
    rule = THRESHOLD[field]
    checks = rows(data, 'section_gradient', (len(sites) - 1) * len(depths))
    count = hits = 0
    best, largest, signed = None, -1, {}
    for pos, row in enumerate(checks):
        i, j = divmod(pos, len(depths))
        a, b = sites[i], sites[i + 1]
        link, length, hours = route(a, b)
        for key, value in (('from_station', i), ('to_station', i + 1), ('first_wmo', str(a.wmo)),
                           ('second_wmo', str(b.wmo)), ('depth_m', depths[j]), ('link', link),
                           ('field', field), ('threshold_per_km', rule)):
            equal(row[key], value, key)
        near(row['leg_km'], length, 1e-7, 'leg_km', errors)
        near(row['time_offset_h'], hours, 1e-8, 'time_offset_h', errors)
        left, right = cells[i][j], cells[i + 1][j]
        valid = link == 'local' and left is not None and right is not None
        for code, key in FIELDS.items():
            expected = (right[code] - left[code]) / length if valid else None
            near(row[key + '_per_km'], expected, 1e-10, key + '_per_km', errors)
        decision = None
        if valid:
            size = abs(right[field] - left[field]) / length
            decision = size >= rule
            count += 1
            hits += decision
            if size > largest:
                largest, best = size, row
        check(row['candidate'] is decision, 'Front threshold or missing value changed.')
        signed[a.wmo, b.wmo, depths[j]] = row[FIELDS[field] + '_per_km']
    summary = one(data, 'front_summary')
    expected = [count, hits, len(checks) - count]
    equal([summary[k] for k in ('eligible', 'candidates', 'unavailable')], expected,
          'Front counts')
    equal((summary['field'], summary['threshold_per_km']), (field, rule), 'Front criterion')
    equal(summary['strongest'], best, 'Strongest complete gradient')
    return expected, signed


def between(data, sites, cells, field, errors):
    """The two instruments have a diagonal covariance in the selected property."""
    counts, result = Counter(), {}
    placements = rows(data, 'section_between', (len(sites) - 1) * len(FRACTIONS))
    distance_so_far = 0
    for index, row in enumerate(placements):
        i, offset = divmod(index, len(FRACTIONS))
        f = FRACTIONS[offset]
        a, b = sites[i], sites[i+1]
        link, length, hours = route(a, b)
        if link == 'local' and length > 200:
            link = 'spacing'
        s, t = SIGMA[a.wmo], SIGMA[b.wmo]
        for key, value in (('from_station', i), ('to_station', i+1), ('field', field),
                           ('link', link), ('fraction', f), ('max_km', 200),
                           ('sigma_from', s), ('sigma_to', t)):
            equal(row[key], value, key)
        near(row['distance_km'], distance_so_far + f * length, 1e-7, 'betweenDistanceKm', errors)
        near(row['leg_km'], length, 1e-7, 'leg_km', errors)
        near(row['time_offset_h'], hours, 1e-8, 'time_offset_h', errors)
        if offset + 1 == len(FRACTIONS):
            distance_so_far += length
        for j, (depth, value) in enumerate(zip(DEPTHS, row['levels'], strict=True)):
            left, right = cells[i][j], cells[i + 1][j]
            estimate = uncertainty = None
            if link != 'local':
                tag = 'blocked'
            elif left is None or right is None:
                tag = 'missing'
            else:
                tag = 'linear'
                estimate = left[field] + f * (right[field] - left[field])
                uncertainty = math.sqrt((1 - f)**2 * s**2 + f**2 * t**2)
            counts[tag] += 1
            equal((value['method'], value['depth_m']), (tag, depth), 'Between-station method')
            near(value['value'], estimate, 1e-8, 'between_' + field, errors)
            near(value['standard_uncertainty'], uncertainty, 1e-14, 'standardUncertainty', errors)
            result[a.wmo, b.wmo, depth, f] = (value['value'], value['standard_uncertainty'])
    return counts, result


def verify_sections(runner):
    errors, by_field, original = {}, {}, {}
    methods, totals = Counter(), []
    for order in (FIVE, FIVE[::-1]):
        sites = [runner.sites[n] for n in order]
        amount = Counter()
        for field in FIELDS:
            args = ['--section=' + csv(DEPTHS),
                    '--between=' + csv((field, 200, *FRACTIONS)),
                    '--sigma=' + csv(SIGMA[n] for n in order)]
            if field in THRESHOLD:
                args.append('--front=' + csv((field, THRESHOLD[field])))
            data = runner.cli(order, *args)
            cells, tags = section(data, sites, DEPTHS, errors)
            if field == 'ct':
                methods.update(tags)
            signed = {}
            if field in THRESHOLD:
                counts, signed = gradients(data, sites, DEPTHS, cells, field, errors)
                equal(counts, [13, {'ct': 5, 'sa': 1, 'rho': 2, 'sigma0': 2}[field], 27],
                      'Five-site front regression')
                by_field[field] = counts
            numbers, estimates = between(data, sites, cells, field, errors)
            amount.update(numbers)
            if order == FIVE:
                original[field] = signed, estimates
            else:
                previous, forward = original[field]
                for (a, b, d), value in signed.items():
                    expected = previous[b, a, d]
                    near(value, None if expected is None else -expected, 1e-12,
                         'reversedGradient', errors)
                for (a, b, d, f), pair in estimates.items():
                    for x, y in zip(pair, forward[b, a, d, 1 - f], strict=True):
                        near(x, y, 1e-11, 'reversedBetween', errors)
        equal(amount, {'linear': 195, 'missing': 105, 'blocked': 300}, '600 interpolations')
        totals.append(dict(amount))
    equal(methods, {'outside': 22, 'linear': 56, 'no_data': 20, 'gap': 2}, 'Vertical coverage')
    return {'depthMethodsBothOrders': dict(methods),
            'frontEligibleHitUnavailablePerOrder': by_field, 'betweenForward': totals[0],
            'betweenReverse': totals[1], 'maxAbs': errors}
