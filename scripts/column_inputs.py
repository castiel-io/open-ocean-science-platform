"""Read only the pinned reference arrays and the fixed-size fields used by this check."""
from collections import Counter
from hashlib import sha256
import json
import math
import re
import struct


class CheckError(ValueError):
    """An explanation containing no file system or station metadata."""


def require(ok, message):
    if not ok:
        raise CheckError(message)


# Only for the nine hash-verified CDF-1 files. N_HISTORY is unlimited, but all
# nine variables read below are fixed N_PROF by N_LEVELS arrays.
def adjusted_fields(blob):
    require(blob[:4] == b'CDF\x01', 'Expected a pinned CDF-1 file.')
    at = 8

    def word():
        nonlocal at
        require(at + 4 <= len(blob), 'Truncated CDF header.')
        result, = struct.unpack_from('>I', blob, at)
        at += 4
        return result

    def skip(size):
        nonlocal at
        begin = at
        at += (size + 3) // 4 * 4
        require(at <= len(blob), 'Truncated CDF header.')
        return blob[begin:begin + size]

    def name():
        return skip(word()).decode('ascii')

    def entries(tag):
        actual, n = word(), word()
        require((actual == tag or (actual, n) == (0, 0)) and n <= 4096,
                'Invalid CDF list.')
        return range(n)

    def attributes():
        for _ in entries(12):
            name()
            dtype, n = word(), word()
            require(1 <= dtype <= 6, 'Unknown CDF type.')
            skip(n * (1, 1, 2, 4, 4, 8)[dtype - 1])

    dims = [(name(), word()) for _ in entries(10)]
    shape = dict(dims)
    np, nz = shape['N_PROF'], shape['N_LEVELS']
    require(1 <= np <= 2 and 1 <= nz <= 500, 'Unexpected pinned shape.')
    attributes()
    keys = ('PRES_ADJUSTED', 'TEMP_ADJUSTED', 'PSAL_ADJUSTED')
    wanted = [k + suffix for suffix in ('', '_ERROR', '_QC') for k in keys]
    arrays = {}
    for _ in entries(11):
        key = name()
        rank = word()
        require(rank <= len(dims), 'Unexpected CDF rank.')
        axes = [dims[word()][0] for _ in range(rank)]
        attributes()
        dtype, size, offset = word(), word(), word()
        if key in wanted:
            qc = key.endswith('_QC')
            width = 1 if qc else 4
            require(key not in arrays and axes == ['N_PROF', 'N_LEVELS'] and
                    dtype == (2 if qc else 5) and size >= width * np * nz and
                    offset + size <= len(blob), 'Unexpected adjusted field layout.')
            arrays[key] = struct.unpack_from('>' + str(np * nz) + ('B' if qc else 'f'),
                                             blob, offset)
    require(set(arrays) == set(wanted), 'An adjusted field is missing.')
    return np, nz, [arrays[key] for key in wanted]


def check_adjusted(row, expected):
    values = tuple(row[k] for k in ('p_dbar', 't90_c', 'sp', 'p_error', 't_error', 'sp_error'))
    require(values == expected[:6] and expected[6:] == (49, 49, 49),
            'Raw adjusted values, errors or QC flags differ from the selected records.')
    require(all(math.isfinite(x) for x in values) and
            all(0 <= e < 99999 for e in values[3:]), 'Invalid adjusted error.')


def observations(files, lines):
    raw = {}
    for path in files:
        match = re.fullmatch(r'D(\d{7})_(\d{3})\.nc', path.name)
        require(match, 'Unexpected pinned filename.')
        wmo, cycle = map(int, match.groups())
        raw[wmo, cycle] = adjusted_fields(path.read_bytes())
    require(len(raw) == 9, 'Expected nine distinct observation files.')
    metadata, casts, summaries = {}, {}, {}
    identities, slots = [], set()
    for line in lines.splitlines():
        row = json.loads(line)
        key = (int(row['wmo']), row['cycle'], row['profile'])
        kind = row['kind']
        np, nz, arrays = raw[key[:2]]
        require(type(key[2]) is int and 0 <= key[2] < np, 'Unexpected profile index.')
        if kind == 'profile':
            require(key not in metadata and row['slots'] == nz, 'Invalid profile metadata.')
            metadata[key] = row
            casts[key] = []
            continue
        require(key in metadata, 'Missing profile metadata.')
        if kind == 'science':
            require(key not in summaries, 'Duplicate profile summary.')
            summaries[key] = row
            continue
        level = row['level']
        require(kind in ('level', 'rejected') and type(level) is int and 0 <= level < nz
                and (*key, level) not in slots, 'Invalid or duplicate level.')
        slots.add((*key, level))
        if kind == 'rejected':
            continue
        offset = key[2] * nz + level
        expected = tuple(array[offset] for array in arrays)
        check_adjusted(row, expected)
        m = metadata[key]
        identities.append((*key, level, row['sp'], row['t90_c'], row['p_dbar'], m['lon'], m['lat']))
        casts[key].append(row)
    require(len(metadata) == 14 and len(identities) == 1734 and len(slots) == 1734 + 909,
            'Unexpected profile, accepted or rejected sample count.')
    digest = sha256()
    for item in sorted(identities):
        digest.update(struct.pack('>4I5d', *item))
    require(digest.hexdigest() == '938b8e76b33919425faa915696910fe7a682c45ff78de05091a9ec2ed1d66628',
            'Selected observations or locations changed.')
    status = Counter(m['status'] for m in metadata.values())
    require(status == {'included': 10, 'excluded_mode': 3, 'no_eligible_data': 1},
            'Profile selection changed.')
    usable = {}
    for key, rows in casts.items():
        profile = metadata[key]
        require(profile['accepted'] == len(rows) and
                (profile['status'] == 'included') == bool(rows) == (key in summaries),
                'Profile and summary disagree.')
        if rows:
            usable[key] = (profile, rows, summaries[key])
    return usable, dict(status), digest.hexdigest()


def standards(header):
    def column(key, size):
        pattern = r'\b' + key + r'\[' + str(size) + r'\]\s*=\s*\{([^}]+)'
        text = re.search(pattern, header)[1]
        values = [float(s) for s in text.rstrip().rstrip(',').split(',')]
        require(len(values) == size and all(math.isfinite(x) for x in values),
                'Reference column length or value changed.')
        return values

    codes = ('sa_from_sp', 'ct_from_t', 'rho', 'sound_speed', 'z_from_p', 'sigma0',
             'n2', 'p_mid_n2')
    tolerances = {k: float(re.search(r'#define\s+' + k + r'_ca\s+(\S+)', header)[1])
                  for k in codes}
    require(all(math.isfinite(v) and v > 0 for v in tolerances.values()),
            'Invalid GSW-C tolerances.')
    lat = column('lat_cast', 3)
    states = list(zip(*(column(k, 135) for k in ('p', 'sa', 'ct')), strict=True))
    targets = list(zip(column('n2', 132), column('p_mid_n2', 132), strict=True))
    pairs, answers = [], []
    for i, (n2, midpoint) in enumerate(targets):
        cast, level = divmod(i, 44)
        j = cast * 45 + level
        values = (lat[cast], *states[j], *states[j + 1])
        valid = all(abs(x) < 1e10 for x in values)
        require(valid == (abs(n2) < 1e10) == (abs(midpoint) < 1e10),
                'Reference masks disagree.')
        if valid:
            pairs.append(values)
            answers.append((n2, midpoint))
    require(len(pairs) == 95, 'Expected 95 standard intervals.')
    return pairs, answers, tolerances
