"""Offline comparison of the release JS cmd/hydro with independent numeric checks."""
import argparse
from hashlib import sha256
import json
from pathlib import Path
import struct
import subprocess
import sys
import tempfile

from hydro_reference import (ALL, NORTH, SOUTH, ROOT, HydroError, Runner, equal, one)
from hydro_sections import gradients, section, verify_sections
from hydro_transport import flows, transects, transport
from hydro_regions import mixing, objective
from hydro_modes import verify_modes


def controls(runner):
    """Check specific usage errors, with no partial data or crashed processes."""
    fixed = '--section=10,100'
    obj = '--objective=ct,6,2,0.2,75,120'
    cases = (
        (NORTH, ['--section=100,10'], 'increasing section depths'),
        (NORTH, ['--front=ct,0.005'], 'requires section depths'),
        (NORTH, [fixed, '--front=speed,0.005'], 'threshold per km'),
        (NORTH, [fixed, '--front=ct,0'], 'threshold per km'),
        (NORTH, [fixed, '--between=ct,200,1', '--sigma=0.1,0.2'], 'strictly between'),
        (NORTH, [fixed, '--between=ct,200,0.5', '--sigma=0.1'], 'per station'),
        (NORTH, [fixed, '--between=ct,200,0.5', '--sigma=-0.1,0.2'], 'nonnegative'),
        (SOUTH, ['--flow=700,10'], 'continuously cover'),
        ((NORTH[0], NORTH[0]), ['--flow=700,10'], 'Duplicate profile'),
        (NORTH, ['--transport=700,100,10'], 'bounds must increase'),
        (NORTH, [fixed, obj], 'Invalid number of values'),
        (NORTH, [fixed, obj, '--domain=5,77,12,80,64,64'], '4096 total depth cells'),
        (NORTH, ['--mixing=33,1,34,2,35,3'], 'well-resolved triangle'),
        (NORTH, ['--mixing=33,1,34,2,33,1'], 'well-resolved triangle'),
        (NORTH, ['--wavelength=5,10'], 'require vertical mode settings'),
        (NORTH, ['--modes=200,200,3'], 'vertical modes'),
        (NORTH, ['--modes=200,400,9'], 'vertical modes'),
        (NORTH, ['--modes=200,400,3', '--wavelength=10,5'], 'increasing horizontal wavelengths'),
        (NORTH, ['--modes=200,400,3', '--wavelength=0.001'], 'increasing horizontal wavelengths'),
    )
    for names, args, error in cases:
        runner.cli(names, *args, reject=error)
    equal(runner.rejected, len(cases), 'Rejected requests')

    # A valid command can still have no permitted estimate.
    data = runner.cli(NORTH, fixed, '--between=ct,1,0.5', '--sigma=0.1,0.2')
    between = one(data, 'section_between')
    equal(between['link'], 'spacing', 'Spacing limit')
    for depth, row in zip((10, 100), between['levels'], strict=True):
        equal((row['depth_m'], row['method'], row['value'], row['standard_uncertainty']),
              (depth, 'blocked', None, None), 'Blocked estimate')
    names = (5900400, NORTH[0])
    sites = [runner.sites[n] for n in names]
    data = runner.cli(names, fixed, '--front=ct,0.005', '--transport=700,10,100,700')
    cells, _ = section(data, sites, (10, 100), {})
    counts, _ = gradients(data, sites, (10, 100), cells, 'ct', {})
    equal(counts, [0, 0, 2], 'Estimated observation times')
    leg, total = one(data, 'transport_leg'), one(data, 'transport_summary')
    equal((leg['status'], leg['layers'], leg['left_relative_sv'], total['status'],
           total['left_relative_sv']), ('estimated_time', [], None, 'incomplete', None),
          'Transport with estimated time')
    return dict(rejected=runner.rejected, validButBlocked=['spacing', 'estimated_time'])


def tool_identity():
    folder = Path(__file__).resolve().parent
    tools = ('verify_hydro.py', 'hydro_reference.py', 'hydro_reference.c', 'hydro_sections.py',
             'hydro_transport.py', 'hydro_regions.py', 'hydro_modes.py', 'verify_science.py')
    stamp = sha256()
    for name in tools:
        stamp.update(name.encode('ascii') + b'\0')
        stamp.update((folder / name).read_bytes().replace(b'\r\n', b'\n') + b'\0')
    return stamp.hexdigest()


def run(platform, cache):
    with tempfile.TemporaryDirectory(prefix='hydro-') as tmp:
        runner = Runner(platform, cache, Path(tmp))
        counts = [len(runner.sites[n].levels) for n in ALL]
        equal(counts, [228, 176, 0, 498, 427, 55, 109, 110, 109], 'Accepted primary levels')
        return {
            'toolsSha256': tool_identity(),
            'inputs': {'identitySha256': runner.pins, 'stations': ALL, 'levels': counts,
                       'gswFiles': 7},
            'sections': verify_sections(runner),
            'flows': flows(runner),
            'transport': transport(runner),
            'transects': transects(runner),
            'objective': objective(runner),
            'mixing': mixing(runner),
            'waves': verify_modes(runner),
            'controls': controls(runner),
            'cliCalls': runner.commands,
        }


class Parser(argparse.ArgumentParser):
    def error(self, message):
        raise HydroError('Invalid arguments. Use --help for local input options.')


def main():
    parser = Parser(description=__doc__, allow_abbrev=False)
    parser.add_argument('--platform', type=Path, default=ROOT / '_build/platform/inputs',
                        help='Directory of the nine pinned Argo files')
    parser.add_argument('--cache', type=Path, default=ROOT / '_build/science',
                        help='Directory of GSW-C source, headers and license')
    try:
        args = parser.parse_args()
        result = run(args.platform, args.cache)
        print(json.dumps(result, indent=2, allow_nan=False))
    except HydroError as exc:
        sys.exit(str(exc))
    except (OSError, ValueError, TypeError, LookupError, ArithmeticError, struct.error,
            subprocess.SubprocessError):
        sys.exit('Hydro check failed. Check local inputs, toolchain and release CLI output.')


if __name__ == '__main__':
    main()
