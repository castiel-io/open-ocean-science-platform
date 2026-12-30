"""Offline check of Tethys column diagnostics using pinned Argo observations and GSW-C."""
import argparse
from collections import Counter
from hashlib import sha256
import json
import math
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

from verify_science import ROOT, PINS, prepare
from column_inputs import CheckError, observations, require, standards
from column_checks import (CORNERS, LIMITS, SIGNS, STATE, WIDTHS, between, check_slope,
                           compare, layer, maximum, mixed_layer, sensitivity, validate_pair, verify_peaks,
                           window, window_control)

HERE = Path(__file__).resolve().parent
BUILD = ROOT / '_build/js/release/build/cmd'
ARGO = BUILD / 'argo/argo.js'
WATER = BUILD / 'watercheck/watercheck.js'


def invoke(command, cwd, label, text=''):
    result = subprocess.run(command, cwd=cwd, input=text.encode('ascii'),
                            capture_output=True, timeout=180)
    require(result.returncode == 0, label + ' failed.')
    return result.stdout.decode('utf-8')


def compile_reference(directory):
    shutil.copyfile(HERE / 'column_reference.c', directory / 'column_reference.c')
    sources = ['column_reference.c', 'gsw_oceanographic_toolbox.c', 'gsw_saar.c']
    if sys.platform == 'win32':
        name = 'column_reference.exe'
        command = ['cl', '/nologo', '/O2', '/fp:precise', '/TP', '/EHsc',
                   '/D_CRT_SECURE_NO_WARNINGS', *sources, '/Fe:' + name]
    else:
        name = 'column_reference'
        command = ['cc', '-O2', '-ffp-contract=off', *sources, '-lm', '-o', name]
    require(shutil.which(command[0]), 'Missing C compiler. See docs/validation.md.')
    invoke(command, directory, 'Compiling GSW-C')
    return directory / name


def compile_probe(directory):
    # Only the current checkout's production seawater package and the core library.
    # The adapter is a template to keep this one-off test out of the distributed library.
    source, driver = directory / 'seawater', directory / 'probe'
    source.mkdir(parents=True)
    driver.mkdir()
    (directory / 'moon.mod').write_text(
        'name = "check/columns"\nversion = "0.0.1"\n', encoding='ascii')
    (driver / 'moon.pkg').write_text(
        'import { "check/columns/seawater", "moonbitlang/core/json" }\n'
        'pkgtype(kind: "executable")\n', encoding='ascii')
    shutil.copyfile(HERE / 'column_probe.mbt.in', driver / 'main.mbt')
    shutil.copyfile(ROOT / 'seawater/moon.pkg', source / 'moon.pkg')
    for path in (ROOT / 'seawater').glob('*.mbt'):
        if not path.name.endswith(('_test.mbt', '_wbtest.mbt')):
            shutil.copyfile(path, source / path.name)
    invoke(['moon', 'build', 'probe', '--target', 'js', '--release', '--frozen', '-j', '2'],
           directory, 'Building the MoonBit probe')
    return directory / '_build/js/release/build/probe/probe.js'


def reference(exe, operation, inputs):
    text = ''.join(' '.join(map(str, (i, *values))) + '\n' for i, values in enumerate(inputs))
    lines = invoke([exe, operation], exe.parent, 'GSW-C ' + operation, text).splitlines()
    width = 7 if operation == 'points' else 8
    require(len(lines) == len(inputs), 'Incomplete GSW-C output.')
    results = []
    for i, line in enumerate(lines):
        token, *strings = line.split()
        numbers = tuple(map(float, strings))
        require(int(token) == i and len(numbers) == width and
                all(math.isfinite(v) and abs(v) < 1e10 for v in numbers),
                'Invalid GSW-C result.')
        results.append(numbers)
    return results


def point_inputs(casts):
    inputs, levels = [], []
    for profile, rows, _ in casts.values():
        for row in rows:
            levels.append(row)
            for s, t in SIGNS:
                inputs.append((row['sp'] + s * row['sp_error'], row['t90_c'] + t * row['t_error'],
                               row['p_dbar'], profile['lon'], profile['lat']))
    return inputs, levels


def point_states(directory, exe, casts, limits):
    inputs, levels = point_inputs(casts)
    path = directory / 'observed-inputs.json'
    path.write_text(json.dumps(inputs, allow_nan=False, separators=(',', ':')), encoding='ascii')
    moon = json.loads(invoke(['node', WATER, directory, path], directory, 'MoonBit watercheck'))
    gsw = reference(exe, 'points', inputs)
    maxima = {}
    require(len(moon) == len(inputs), 'Incomplete MoonBit water output.')
    for i, (actual, ref) in enumerate(zip(moon, gsw, strict=True)):
        require(ref[6] == 1 and len(actual) == 5, 'Point outside the GSW validity funnel.')
        for j, value in enumerate(actual):
            compare(value, ref[j], limits[LIMITS[j]], STATE[j], maxima)
        if i % len(SIGNS) == 0:
            row = levels[i // len(SIGNS)]
            require(tuple(actual) == tuple(row[k] for k in STATE[:5]),
                    'The two MoonBit entry points disagree on a selected level.')
            compare(row[STATE[5]], ref[5], limits[LIMITS[5]], STATE[5], maxima)
    return moon, gsw, maxima


def requests(casts, states, standard):
    """Keep each nominal pair next to its 16 cases. Reuse four states per endpoint."""
    pairs, offsets = list(standard), {}
    cursor = 0
    for key, (profile, rows, _) in casts.items():
        offsets[key] = []
        for i, (a, b) in enumerate(zip(rows, rows[1:])):
            if not between(a, b):
                continue
            offsets[key].append(len(pairs))
            start = len(SIGNS) * (cursor + i)
            for x, y in ((0, 0), *CORNERS):
                pairs.append((profile['lat'], a['p_dbar'], *states[start + x][:2],
                              b['p_dbar'], *states[start + len(SIGNS) + y][:2]))
        # These pinned observations have no gaps. Fail if a new selection changes that.
        require(len(offsets[key]) == len(rows) - 1, 'Pinned profiles lost continuity.')
        cursor += len(rows)
    require(cursor * len(SIGNS) == len(states), 'Unused water states.')
    return pairs, offsets


def evaluate_pairs(exe, probe, casts, standard, answers, limits, moon_states, gsw_states):
    moon_inputs, addresses = requests(casts, moon_states, standard)
    c_inputs, control = requests(casts, gsw_states, standard)
    require(addresses == control, 'Backends requested different level pairs.')
    moon = json.loads(invoke(['node', probe], probe.parent, 'MoonBit layer probe',
                             json.dumps(moon_inputs, separators=(',', ':'), allow_nan=False)))
    gsw = reference(exe, 'pairs', c_inputs)
    nominal = [i for indices in addresses.values() for i in indices]
    # Hold the converted salinity and temperature fixed in an additional formula-only check.
    fixed = reference(exe, 'pairs', [moon_inputs[i] for i in nominal])
    maxima = {key: {} for key in ('standardTable', 'standard', 'observed', 'perturbed',
                                   'observedSameInputs')}
    require(len(moon) == len(gsw) == len(c_inputs), 'Missing layer output.')
    terms = {}
    for i, (pair, ref, result) in enumerate(zip(c_inputs, gsw, moon, strict=True)):
        if i < len(standard):
            group = 'standard'
            for name, value, index in (('n2', answers[i][0], 0), ('p_mid_n2', answers[i][1], 1)):
                compare(ref[index], value, limits[name], name + 'C', maxima['standardTable'])
                compare(result[5 if index == 0 else 2], value, limits[name],
                        name + 'MoonBit', maxima['standardTable'])
        else:
            group = 'perturbed' if (i - len(standard)) % (len(CORNERS) + 1) else 'observed'
        term = validate_pair(pair, ref, result, limits, maxima[group])
        if group == 'observed':
            terms[i] = term
    for i, ref in zip(nominal, fixed, strict=True):
        validate_pair(moon_inputs[i], ref, moon[i], limits, maxima['observedSameInputs'])
    return addresses, gsw, moon, terms, maxima


def describe_peak(item):
    require(item is not None, 'Missing peak in example cast.')
    return {'topM': item.top_m, 'bottomM': item.bottom_m, 'ctPerM': item.ct_c_per_m,
            'saPerM': item.sa_g_kg_per_m, 'sigma0PerM': item.sigma0_kg_m3_per_m,
            'n2': item.n2, 'thermal': item.thermal, 'haline': item.haline,
            'soundSpeedPerM': item.speed_per_s, 'pressureOverlap': item.pressure_overlap}


def check_windows(gsw_layers, moon_rows, moon_layers, limits, counts, maxima):
    control = window_control(moon_rows, moon_layers)
    peaks = {}
    labels = ('ctPerM', 'saPerM', 'sigma0PerM', 'n2', 'soundSpeedPerM')
    for width in WIDTHS:
        accepted = []
        for left in range(10, 1000 - width + 1, 5):
            reason, values = window(gsw_layers, left, width)
            status, oracle = control(left, width)
            require(reason == status, 'Window selection disagrees with endpoint control.')
            counts[width][reason] += 1
            if reason != 'included':
                continue
            for label, value, expected in zip(labels, values, oracle, strict=True):
                # Local regression bounds for finite differences, with the table limit for N².
                tolerance = limits['n2'] if label == 'n2' else 1e-8
                compare(value, expected, tolerance, label, maxima)
            accepted.append((left, values))
        if accepted:
            top = max(accepted, key=lambda v: abs(v[1][0]))
            stable = [v for v in accepted if v[1][3] > 0]
            if stable:
                strong = max(stable, key=lambda v: v[1][3])
                peaks[str(width)] = {
                    'eligible': len(accepted),
                    'ctRangeM': [top[0], top[0] + width], 'ctPerM': top[1][0],
                    'n2RangeM': [strong[0], strong[0] + width], 'n2': strong[1][3]}
    return peaks


def diagnose(casts, addresses, gsw_states, gsw, moon, terms, limits):
    stats, sensitivity_counts = Counter(), Counter()
    windows = {width: Counter() for width in WIDTHS}
    window_errors, slope_errors, examples = {}, {}, {}
    min_dz, max_dz, mld_error = math.inf, 0, 0
    cursor = 0
    for key, (profile, rows, summary) in casts.items():
        converted = []
        for row in rows:
            values = gsw_states[cursor][:6]
            converted.append({**row, **dict(zip(STATE, values, strict=True))})
            cursor += len(SIGNS)
        mld = mixed_layer(converted)
        require(mld is not None, 'Missing mixed-layer depth in the selected profiles.')
        compare(mld, profile['mld_m'], 1e-6, 'mixedLayerM')
        mld_error = max(mld_error, abs(mld - profile['mld_m']))
        spans, direct = [], []
        for j, i in enumerate(addresses[key]):
            a, b = converted[j:j + 2]
            current = layer(a, b, gsw[i][1], gsw[i][0], terms[i])
            spans.append(current)
            up, down, pm, thermal, haline, n2 = moon[i]
            compare(up, a['depth_m'], limits['z_from_p'], 'upperDepth')
            compare(down, b['depth_m'], limits['z_from_p'], 'lowerDepth')
            direct.append(layer(rows[j], rows[j + 1], pm, n2, (thermal, haline)))
            dz = current.bottom_m - current.top_m
            for field, code in (('ct_c_per_m', 'ct_from_t'), ('sa_g_kg_per_m', 'sa_from_sp'),
                                ('sigma0_kg_m3_per_m', 'sigma0'), ('speed_per_s', 'sound_speed')):
                check_slope(getattr(direct[-1], field), getattr(current, field),
                            dz, code, limits, field, slope_errors)
            min_dz, max_dz = min(min_dz, dz), max(max_dz, dz)
            stats['intervals'] += 1
            stats['pressureOverlap'] += current.pressure_overlap
            stats['equalPressureBoundary'] += b['p_dbar'] - a['p_dbar'] == a['p_error'] + b['p_error']
            stats['positive'] += current.n2 > 0
            stats['negative'] += current.n2 < 0
            stats['negativeWithOverlap'] += current.n2 < 0 and current.pressure_overlap
            stats['speedIncreasing'] += current.speed_per_s > 0
            stats['speedDecreasing'] += current.speed_per_s < 0
            variants = gsw[i + 1:i + 1 + len(CORNERS)]
            require(all(r[1] == current.mid_dbar for r in variants),
                    'Fixed-pressure scenarios changed midpoint pressure.')
            stays_negative, can_be_positive = sensitivity([r[0] for r in variants])
            sensitivity_counts['combinations'] += len(variants)
            if current.n2 < 0:
                sensitivity_counts['negativeRetainedSharedSigns'] += stays_negative
                sensitivity_counts['negativeCanTurnPositive'] += can_be_positive
            elif current.n2 > 0:
                sensitivity_counts['positiveCanTurnNegative'] += min(v[0] for v in variants) < 0
        below = [s for s in spans if s.top_m >= mld]
        verify_peaks(spans, summary['all'], limits)
        verify_peaks(below, summary['below_mld'], limits)
        stats['profilesChecked'] += 1
        window_peaks = check_windows(spans, rows, direct, limits, windows, window_errors)
        if key in ((5900400, 1, 0), (6902746, 1, 0)):
            examples[str(key[0])] = {
                'cycle': key[1], 'profile': key[2], 'mixedLayerM': mld,
                'belowMixedLayer': {
                    name: describe_peak(maximum(below, metric)) for name, metric in (
                        ('temperature', 'ct_c_per_m'), ('salinity', 'sa_g_kg_per_m'),
                        ('density', 'sigma0_kg_m3_per_m'), ('stratification', 'n2'),
                        ('soundSpeed', 'speed_per_s'))},
                'windows': window_peaks}
    require(cursor == len(gsw_states), 'Unmatched states at end of input.')
    counts = sum(windows.values(), Counter())
    return {
        'observed': {**stats, 'minSpacingM': min_dz, 'maxSpacingM': max_dz,
                     'slopeMaxAbs': slope_errors,
                     'mixedLayerMaxAbsErrorM': mld_error},
        'windows': {'total': sum(counts.values()), 'included': counts['included'],
                    'excluded': sum(counts.values()) - counts['included'],
                    'byWidthM': {str(k): dict(v) for k, v in windows.items()},
                    'maxAbs': window_errors},
        'perturbations': {'pressureHeldFixed': True, **sensitivity_counts},
        'examples': examples}


def tools_digest():
    files = [HERE / name for name in ('column_checks.py', 'column_inputs.py',
                                       'column_probe.mbt.in', 'column_reference.c',
                                       'verify_columns.py')]
    files.append(ROOT / 'scripts/verify_science.py')
    hashes = [sha256(f.read_bytes().replace(b'\r\n', b'\n')).hexdigest() for f in files]
    return sha256('\n'.join(hashes).encode()).hexdigest()


def run(cache, work):
    require(ARGO.is_file() and WATER.is_file(), 'Build cmd/argo and cmd/watercheck for release JS.')
    stage = work / 'verified'
    stage.mkdir()
    try:
        prepare(cache.resolve(), False, stage)
    except (ValueError, OSError) as error:
        raise CheckError('Missing, unreadable or changed pinned input. Check --cache.') from error
    files = sorted(stage.glob('*.nc'))
    cli = invoke(['node', ARGO, '--science', '--levels', '--atlas', stage, *files],
                 stage, 'Tethys Argo reader')
    casts, status, identity = observations(files, cli)
    standard, answers, limits = standards((stage / 'gsw_check_data.h').read_text(encoding='utf-8'))
    exe = compile_reference(stage)
    probe = compile_probe(work / 'moon')
    moon_states, gsw_states, water_errors = point_states(stage, exe, casts, limits)
    offsets, gsw, moon, terms, pair_errors = evaluate_pairs(
        exe, probe, casts, standard, answers, limits, moon_states, gsw_states)
    results = diagnose(casts, offsets, gsw_states, gsw, moon, terms, limits)
    levels = sum(len(rows) for _, rows, _ in casts.values())
    check_counts(results)
    return {
        'schema': 1,
        'toolsSha256': tools_digest(),
        'inputs': {'files': len(files), 'profiles': sum(status.values()), 'status': status,
                   'selectedLevels': levels, 'adjustedErrorsCompared': levels * 3,
                   'identitySha256': identity,
                   'pinsSha256': sha256('\n'.join(PINS[k] for k in sorted(PINS)).encode()).hexdigest()},
        'comparisons': {'states': len(moon_states), 'standardIntervals': len(standard),
                        'pairRequests': len(moon), 'additionalSameInputPairs': len(terms),
                        'midpointsInFunnel': sum(r[7] == 1 for r in gsw),
                        'n2Tolerance': limits['n2'], 'midpointToleranceDbar': limits['p_mid_n2'],
                        'waterMaxAbs': water_errors, 'pairMaxAbs': pair_errors},
        **results}


def check_counts(result):
    obs, windows, cases = (result[name] for name in ('observed', 'windows', 'perturbations'))
    require((obs['profilesChecked'], obs['intervals'], obs['positive'], obs['negative'],
             obs['pressureOverlap'], obs['negativeWithOverlap']) == (10, 1724, 1592, 132, 1055, 113),
            'Interval counts or pressure warnings changed.')
    require((windows['total'], windows['included'], windows['excluded']) == (3840, 2424, 1416)
            and windows['byWidthM'] == {'20': {'included': 922, 'coarse': 1028},
                                        '50': {'included': 1502, 'coarse': 388}},
            'Window coverage or exclusion reasons changed.')
    require((cases['combinations'], cases['negativeRetainedSharedSigns'],
             cases['negativeCanTurnPositive'], cases['positiveCanTurnNegative']) ==
            (27584, 132, 132, 1247), 'Perturbation outcomes changed.')
    example = result['examples']['5900400']['windows']['50']
    require(example['ctRangeM'] == [260, 310] and example['n2RangeM'] == [125, 175],
            'The 50 m reference windows changed.')


class Options(argparse.ArgumentParser):
    def error(self, message):
        raise CheckError('Invalid arguments. Use --help.')


def main():
    parser = Options(description=__doc__, allow_abbrev=False)
    parser.add_argument('--cache', type=Path, default=ROOT / '_build/science',
                        help='Existing directory prepared by verify_science.py')
    options = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix='tethys-columns-') as directory:
        result = run(options.cache, Path(directory))
    print(json.dumps(result, allow_nan=False, indent=2))


if __name__ == '__main__':
    try:
        main()
    except CheckError as error:
        sys.exit('Column check failed. ' + str(error))
    except (OSError, subprocess.SubprocessError, ValueError, LookupError, ArithmeticError, TypeError):
        sys.exit('Column check failed. Check pinned files, release builds and toolchain.')
