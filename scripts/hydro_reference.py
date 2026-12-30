"""Independent observation reader, GSW-C interface and CLI assertions for verify_hydro."""
from dataclasses import dataclass
from hashlib import sha256
import json
import math
from pathlib import Path
import shutil
import struct
import subprocess
import sys

from verify_science import PINS, ROOT

NORTH = (6904086, 6904087)
SOUTH = (5904676, 5904679)
ATLANTIC = (6902746, 6902757, 6902771)
FIVE = (*NORTH, 2900782, *SOUTH)
SEVEN = (*FIVE, 5900400, ATLANTIC[0])
ALL = (*SEVEN, *ATLANTIC[1:])
FIELDS = {'ct': 'ct_c', 'sa': 'sa_g_kg', 'rho': 'rho_kg_m3',
          'sigma0': 'sigma0_kg_m3', 'speed': 'speed_m_s'}
RADIUS = 6371.0
CLI = ROOT / '_build/js/release/build/cmd/hydro/hydro.js'


class HydroError(ValueError):
    pass


def check(ok, message):
    if not ok:
        raise HydroError(message)


def equal(a, b, name):
    check(a == b, name + ' differs.')


def near(a, b, tolerance, name, maxima=None):
    if a is None or b is None:
        check(a is None and b is None, name + ' missing-value mismatch.')
        return
    check(type(a) in (int, float) and type(b) in (int, float), name + ' must be numeric.')
    delta = abs(a - b)
    check(math.isfinite(delta) and delta <= tolerance, name + ' outside tolerance.')
    if maxima is not None:
        maxima[name] = max(maxima.get(name, 0.0), delta)


def csv(values):
    return ','.join(map(str, values))


def rows(data, kind, count=None):
    found = [item for item in data if item['kind'] == kind]
    if count is not None:
        equal(len(found), count, kind + ' count')
    return found


def one(data, kind):
    return rows(data, kind, 1)[0]


def coriolis(latitude):
    return 2 * 7.292115e-5 * math.sin(math.radians(latitude))


def xyz(lon, lat):
    x, y = map(math.radians, (lon, lat))
    return tuple(RADIUS * v for v in (math.cos(x) * math.cos(y), math.sin(x) * math.cos(y),
                                      math.sin(y)))


def distance(a, b):
    """Haversine distance on the public 6,371 km sphere."""
    lon0, lat0 = map(math.radians, a)
    lon1, lat1 = map(math.radians, b)
    h = math.sin((lat1 - lat0) / 2) ** 2
    h += math.cos(lat0) * math.cos(lat1) * math.sin((lon1 - lon0) / 2) ** 2
    return 2 * RADIUS * math.asin(min(1.0, math.sqrt(h)))


@dataclass(frozen=True)
class Level:
    index: int
    p: float
    z: float
    values: dict
    anomaly: float
    n2: float | None  # Interval below this level, used only for continuous adjacent levels.


@dataclass(frozen=True)
class Site:
    wmo: int
    cycle: int
    lon: float
    lat: float
    day: float
    time_qc: int
    levels: list

    @property
    def position(self):
        return self.lon, self.lat


def adjacent(a, b):
    return b.index == a.index + 1 and b.p > a.p and 0 < b.z - a.z <= 100


def primary(blob):
    """Fixed CDF-1 fields only, after checking the nine published file hashes."""
    check(blob[:4] == b'CDF\x01', 'Unexpected observation format.')
    offset = 8

    def integer():
        nonlocal offset
        check(offset + 4 <= len(blob), 'Truncated header.')
        value, = struct.unpack_from('>I', blob, offset)
        offset += 4
        return value

    def block(n):
        nonlocal offset
        start = offset
        offset += 4 * ((n + 3) // 4)
        check(offset <= len(blob), 'Truncated header field.')
        return blob[start:start + n]

    def name():
        return block(integer()).decode('ascii')

    def items(tag):
        actual, count = integer(), integer()
        check((actual == tag or (actual, count) == (0, 0)) and count < 4096,
              'Unexpected CDF list.')
        return range(count)

    def attributes():
        for _ in items(12):
            name()
            code, n = integer(), integer()
            check(1 <= code <= 6, 'Unknown CDF attribute type.')
            block((1, 1, 2, 4, 4, 8)[code - 1] * n)

    dims = [(name(), integer()) for _ in items(10)]
    slots = dict(dims)['N_LEVELS']
    attributes()
    locations = {}
    for _ in items(11):
        key, rank = name(), integer()
        check(rank <= len(dims), 'Unexpected CDF rank.')
        axes = [dims[integer()] for _ in range(rank)]
        attributes()
        code, size, start = integer(), integer(), integer()
        locations[key] = code, axes, size, start

    def field(key, fmt, n=1):
        code, axes, size, start = locations[key]
        check(axes[0][0] == 'N_PROF' and axes[0][1] > 0 and
              math.prod(v for _, v in axes[1:]) == n and
              code == {'s': 2, 'i': 4, 'f': 5, 'd': 6}[fmt], 'Unexpected primary field.')
        spec = '>' + str(n) + fmt
        check(struct.calcsize(spec) <= size and start + size <= len(blob), 'Invalid primary data.')
        values = struct.unpack_from(spec, blob, start)
        return values[0] if n == 1 or fmt == 's' else values

    wmo = int(field('PLATFORM_NUMBER', 's', 8).strip(b'\0 '))
    cycle = field('CYCLE_NUMBER', 'i')
    lon, lat, day = (field(k, 'd') for k in ('LONGITUDE', 'LATITUDE', 'JULD'))
    time = int(field('JULD_QC', 's'))
    check(field('DATA_MODE', 's') == b'D' and field('DIRECTION', 's') == b'A' and
          field('POSITION_QC', 's') == b'1' and time in (1, 8) and
          field('VERTICAL_SAMPLING_SCHEME', 's', 256).startswith(b'Primary sampling') and
          abs(lon) <= 180 and abs(lat) <= 90 and abs(day) < 99999, 'Unexpected primary cast.')
    names = ('PRES_ADJUSTED', 'PSAL_ADJUSTED', 'TEMP_ADJUSTED')
    data = [field(k, 'f', slots) for k in names]
    qc = [field(k + '_QC', 's', slots) for k in names]
    errors = [field(k + '_ERROR', 'f', slots) for k in names]
    points = []
    for i, (p, sp, t) in enumerate(zip(*data, strict=True)):
        if (0 <= p <= 10000 and 2 <= sp <= 41 and -2.5 <= t <= 40 and
                all(q[i] == ord('1') for q in qc) and all(0 <= e[i] < 99999 for e in errors)):
            check(not points or p > points[-1][1], 'Unordered pressure samples.')
            points.append((i, p, sp, t))
    return (wmo, cycle, lon, lat, day, time), points


def stage(platform, cache, work):
    manifests = ROOT / 'browser/platform/data'
    entries = [item for name in ('profiles', 'transects') for item in
               json.loads((manifests / (name + '.json')).read_text(encoding='utf-8'))]
    pins, files = [], {}

    def verified(source, digest):
        check(source.is_file() and source.stat().st_size < 16 * 1024 * 1024,
              'Missing or oversized pinned input.')
        data = source.read_bytes()
        check(sha256(data).hexdigest() == digest, 'Pinned input SHA-256 mismatch.')
        pins.append(digest)
        target = work / source.name
        target.write_bytes(data)
        return target

    for wmo in ALL:
        name = 'D' + str(wmo) + ('_010.nc' if wmo == 2900782 else '_001.nc')
        matches = [item['sha256'] for item in entries if Path(item['path']).name == name]
        equal(len(matches), 1, 'Manifest entry count')
        files[wmo] = verified(platform / name, matches[0])
    for name, digest in sorted(PINS.items()):
        if not name.endswith('.nc'):
            check(name == Path(name).name, 'Unexpected GSW-C input name.')
            verified(cache / name, digest)
    equal(len(pins), 16, 'Pinned file count')
    return files, sha256('\n'.join(pins).encode()).hexdigest()


def process(command, cwd, text='', reject=None):
    result = subprocess.run(command, cwd=cwd, input=text.encode('ascii'),
                            capture_output=True, timeout=120)
    if reject is not None:
        check(result.returncode == 2 and not result.stdout and reject.encode() in result.stderr,
              'Unexpected CLI rejection for ' + reject + '.')
        return ''
    check(result.returncode == 0, 'A required compiler, reference or CLI call failed.')
    return result.stdout.decode('utf-8')


def reject_nonfinite(_):
    raise HydroError('Nonfinite JSON output.')


class Runner:
    def __init__(self, platform, cache, work):
        check(CLI.is_file(), 'Build cmd/hydro for release JS first.')
        self.work = work
        self.files, self.pins = stage(platform, cache, work)
        self.commands = 0
        self.rejected = 0
        self.depths = {}
        shutil.copyfile(Path(__file__).with_suffix('.c'), work / 'hydro_reference.c')
        sources = ['hydro_reference.c', 'gsw_oceanographic_toolbox.c', 'gsw_saar.c']
        if sys.platform == 'win32':
            self.exe = work / 'reference.exe'
            command = ['cl', '/nologo', '/O2', '/fp:precise', '/TP', '/EHsc',
                       '/D_CRT_SECURE_NO_WARNINGS', *sources, '/Fe:reference.exe']
        else:
            self.exe = work / 'reference'
            command = ['cc', '-O2', '-ffp-contract=off', *sources, '-lm', '-o', 'reference']
        check(shutil.which(command[0]), 'A C compiler is required. See docs/validation.md.')
        process(command, work)
        self.sites = {n: self.station(n) for n in ALL}

    def numeric(self, operation, lines, count, width):
        text = ''.join(' '.join(map(str, line)) + '\n' for line in lines)
        output = process([self.exe, operation], self.work, text)
        result = [tuple(map(float, line.split())) for line in output.splitlines()]
        check(len(result) == count and all(len(v) == width and
              all(math.isfinite(x) and abs(x) < 1e10 for x in v) for v in result),
              'Incomplete or invalid GSW-C calculation.')
        return result

    def station(self, key):
        metadata, samples = primary(self.files[key].read_bytes())
        equal(metadata[:2], (key, 10 if key == 2900782 else 1), 'Profile identity')
        if not samples:
            equal(key, 2900782, 'Unexpected empty profile')
            return Site(*metadata, [])
        lines = [(len(samples), *metadata[2:4]), *(point[1:] for point in samples)]
        values = self.numeric('profile', lines, len(samples), 8)
        levels = []
        for (i, p, _, _), (z, ct, sa, rho, sigma0, speed, anomaly, n2) in zip(samples, values, strict=True):
            fields = dict(ct=ct, sa=sa, rho=rho, sigma0=sigma0, speed=speed)
            levels.append(Level(i, p, z, fields, anomaly, n2 if len(levels)+1 < len(values) else None))
        return Site(*metadata, levels)

    def depth(self, latitude, pressures):
        missing = [(latitude, p) for p in pressures if (latitude, p) not in self.depths]
        if missing:
            values = self.numeric('depth', missing, len(missing), 1)
            self.depths.update((key, val[0]) for key, val in zip(missing, values, strict=True))
        return [self.depths[latitude, p] for p in pressures]

    def cli(self, names, *args, reject=None):
        command = ['node', CLI, '--atlas', self.work, *args, *(self.files[n] for n in names)]
        text = process(command, self.work, reject=reject)
        self.commands += 1
        self.rejected += int(reject is not None)
        return [json.loads(line, parse_constant=reject_nonfinite) for line in text.splitlines()]
