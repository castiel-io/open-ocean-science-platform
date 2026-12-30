"""Two-station objective mapping and linear mixing for the published fixtures."""
from collections import Counter
from fractions import Fraction
import math

from hydro_reference import FIELDS, NORTH, SEVEN, check, csv, distance, equal, near, rows, xyz
from hydro_sections import section

GRID_DEPTHS = (0, 10, 100, 200)
BACKGROUND = {'ct': 6, 'sa': 35, 'sigma0': 27}
ENDMEMBERS = ((33, -1), (36.5, -1), (35.5, 15))


def correlation(a, b):
    # Straight-line Euclidean chord in km. Neighbor selection uses the surface arc.
    return math.exp(-math.dist(xyz(*a), xyz(*b)) ** 2 / (2 * 75**2))


def solve_two(positions, values, background, cross):
    """Diagonalize the symmetric two-observation covariance in the sum/difference basis."""
    r = correlation(*positions)
    check(r <= 1 - 1e-12, 'Duplicate positions in a two-station solve.')
    diagonal = 1 + (.2 / 2)**2
    k0, k1 = cross
    common = (k0 + k1) / (2 * (diagonal + r))
    contrast = (k0 - k1) / (2 * (diagonal - r))
    weights = common + contrast, common - contrast
    estimate = background + math.fsum(w * (v - background) for w, v in zip(weights, values, strict=True))
    variance = 1 - math.fsum(w * k for w, k in zip(weights, cross, strict=True))
    check(variance >= 0, 'Negative posterior variance.')
    return estimate, 2 * math.sqrt(variance)


def objective(runner):
    counts, errors, original = Counter(), {}, {}
    for names in (NORTH, NORTH[::-1]):
        sites = [runner.sites[n] for n in names]
        positions = [site.position for site in sites]
        for field, background in BACKGROUND.items():
            args = ('--section=' + csv(GRID_DEPTHS), '--domain=5,77,12,80,15,13',
                    '--objective=' + csv((field, background, 2, .2, 75, 120)))
            data = runner.cli(names, *args)
            columns, _ = section(data, sites, GRID_DEPTHS, errors)
            cli = rows(data, 'section_station', 2)
            for j, grid in enumerate(rows(data, 'objective_grid', 4)):
                for key, value in (('field', field), ('depth_m', GRID_DEPTHS[j]),
                                   ('background', background), ('signal_sd', 2),
                                   ('observation_sd', .2), ('length_km', 75),
                                   ('radius_km', 120), ('nx', 15), ('ny', 13)):
                    equal(grid[key], value, key)
                equal(len(grid['cells']), 195, 'Objective grid size')
                for i, cell in enumerate(grid['cells']):
                    point = 5 + .5 * (i % 15), 77 + .25 * (i // 15)
                    equal((cell['lon'], cell['lat']), point, 'Objective grid orientation')
                    ids = [k for k, pos in enumerate(positions) if sites[k].time_qc == 1 and
                           columns[k][j] and distance(pos, point) <= 120]
                    equal(cell['stations'], ids, 'Station membership')
                    expected, sd, same_input = None, None, None
                    if len(ids) == 2:
                        cross = [correlation(pos, point) for pos in positions]
                        values = [columns[k][j][field] for k in ids]
                        expected, sd = solve_two(positions, values, background, cross)
                        values = [cli[k]['levels'][j][FIELDS[field]] for k in ids]
                        same_input, _ = solve_two(positions, values, background, cross)
                    status = 'sparse' if expected is None else 'ok'
                    equal(cell['status'], status, 'Objective availability')
                    counts[status] += 1
                    near(cell['value'], expected, 1e-8, 'estimate', errors)
                    near(cell['value'], same_input, 1e-10, 'estimateSameInputs', errors)
                    near(cell['posterior_sd'], sd, 1e-11, 'posteriorSd', errors)
                    pair = cell['value'], cell['posterior_sd']
                    key = field, j, i
                    if names == NORTH:
                        original[key] = pair
                    else:
                        for actual, forward in zip(pair, original[key], strict=True):
                            near(actual, forward, 1e-11, 'reversedGrid', errors)
    equal(counts, {'ok': 1440, 'sparse': 3240}, 'Objective coverage')
    return {'bothOrders': dict(counts), 'depthsM': list(GRID_DEPTHS), 'nx': 15, 'ny': 13,
            'maxAbs': errors}


def fractions(sa, ct):
    """Exact elimination for these three particular endmembers, in the listed order."""
    # Temperature fixes the third weight. Subtract the first member from the
    # salinity equation to obtain the second weight. The mass balance fixes the first.
    third = (Fraction(ct) + 1) / 16
    second = ((Fraction(sa) - 33) * 2 - 5 * third) / 7
    result = [1 - second - third, second, third]
    tolerance = Fraction(1, 10**10)
    if any(x < -tolerance or x > 1 + tolerance for x in result):
        return None
    clipped = [0 if abs(x) <= tolerance else x for x in result]
    return [float(x / sum(clipped)) for x in clipped]


def mixing(runner):
    counts, errors, forward = Counter(), {}, {}
    for order in (ENDMEMBERS, ENDMEMBERS[::-1]):
        args = '--mixing=' + csv(value for vertex in order for value in vertex)
        output = rows(runner.cli(SEVEN, args), 'water_mass', len(SEVEN))
        for name, mass in zip(SEVEN, output, strict=True):
            site = runner.sites[name]
            equal((mass['wmo'], mass['cycle'], mass['profile']), (str(name), site.cycle, 0),
                  'Water-mass station')
            equal(list(zip(mass['endmember_sa_g_kg'], mass['endmember_ct_c'], strict=True)),
                  list(order), 'Endmember order')
            outside = 0
            for original, row in zip(site.levels, mass['levels'], strict=True):
                equal(row['level'], original.index, 'Water-mass sample index')
                near(row['depth_m'], original.z, 3e-8, 'mixDepthM', errors)
                for code in ('sa', 'ct'):
                    near(row[FIELDS[code]], original.values[code], 1e-9, code, errors)
                expected = fractions(original.values['sa'], original.values['ct'])
                same_input = fractions(row['sa_g_kg'], row['ct_c'])
                key = name, original.index
                if expected is None:
                    equal((row['status'], row['fractions'], row['dominant'], same_input),
                          ('outside', None, None, None), 'Out-of-triangle point')
                    outside += 1
                    continue
                if order != ENDMEMBERS:
                    expected, same_input = expected[::-1], same_input[::-1]
                weights = row['fractions']
                equal(row['status'], 'inside', 'Interior water mass')
                near(math.fsum(weights), 1, 1e-12, 'sumOfFractions', errors)
                for x, y, z in zip(weights, expected, same_input, strict=True):
                    near(x, y, 1e-11, 'fraction', errors)
                    near(x, z, 1e-12, 'fractionSameInputs', errors)
                largest = max(expected)
                winners = [i for i, w in enumerate(expected) if largest - w <= 1e-10]
                equal(row['dominant'], winners[0] if len(winners) == 1 else None, 'Dominant member')
                for j, code in enumerate(('sa', 'ct')):
                    rebuilt = math.fsum(v[j] * w for v, w in zip(order, weights, strict=True))
                    near(rebuilt, row[FIELDS[code]], 1e-10, 'massClosure_' + code, errors)
                if order == ENDMEMBERS:
                    forward[key] = weights
                else:
                    for x, y in zip(weights, forward[key][::-1], strict=True):
                        near(x, y, 1e-12, 'reversedMember', errors)
            eligible = len(site.levels) - outside
            equal((mass['eligible'], mass['outside']), (eligible, outside), 'Membership counts')
            if order == ENDMEMBERS:
                counts.update({'inside': eligible, 'outside': outside})
    equal(counts, {'inside': 1337, 'outside': 156}, 'Water mass coverage')
    return {'uniqueLevels': sum(counts.values()), **counts, 'endmemberOrders': 2, 'maxAbs': errors}
