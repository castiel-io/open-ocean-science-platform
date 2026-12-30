"""Re-extract WOA23 and compute annual anomalies without the workbench."""
from bisect import bisect_left
from collections import Counter, defaultdict
import csv
import gzip
from itertools import product
import math
from statistics import fmean

from january_selection import YEARS
from verify_science import require

BASE = "https://www.ncei.noaa.gov/data/oceans/woa/WOA23/DATA/temperature/"
DATA = "woa23_decav91C0_t01an01.dat.gz"
CSV = DATA.replace(".dat.", ".csv.")
NOAA = {
    DATA: (BASE + "ascii/decav91C0/1.00/" + DATA,
           "a237981299b0a01b7445220fd3cf5e1d19d896caddc0affd962775d893c18be6"),
    CSV: (BASE + "csv/decav91C0/1.00/" + CSV,
          "5d65b1d0dfc2b45a5af010e6461c0bc4955f90bb73e1cf61804afbaa05dac6bb"),
}
VARIABLES = ("anomaly", "t90", "t", "s", "rho", "sigma", "c")


def climatology(cache, grid):
    """The .dat field has ten fixed-width values per line, longitude varying fastest."""
    require((grid["source"], grid["sha256"]) == NOAA[DATA], "Unexpected WOA source")
    lon = [x - 359.5 for x in range(289, 311)]
    lat = [y - 89.5 for y in range(109, 121)]
    require(lon == grid["lon"] and lat == grid["lat"], "Unexpected WOA subset")
    with gzip.open(cache / DATA) as stream:
        field = stream.read().replace(b"\n", b"")
    require(len(field) == 57 * 180 * 360 * 8, "Unexpected WOA layout")

    def value(k, y, x):
        n = 8 * ((k * 180 + y + 109) * 360 + x + 289)
        t = float(field[n:n + 8])
        return None if t == -99.9999 else t

    t = [[[value(k, j, i) for i in range(22)] for j in range(12)] for k in range(47)]
    require(t == grid["t"], "WOA ASCII and workbench subset differ")
    with gzip.open(cache / CSV, "rt", encoding="ascii") as stream:
        next(stream)
        zs = list(map(float, next(stream).split(":")[1].split(",")))[:47]
        require(zs == grid["z"], "WOA standard levels differ")
        cells = {}
        for row in csv.reader(stream):
            y, x = map(float, row[:2])
            if y in lat and x in lon:
                require((y, x) not in cells, "Duplicate WOA point")
                cells[y, x] = [float(s) if s.strip() else None for s in row[2:49]]
    max_error = 0
    missing = 0
    for k, j, i in product(range(47), range(12), range(22)):
        a, b = t[k][j][i], cells.get((lat[j], lon[i]), [None] * 47)[k]
        require((a is None) == (b is None), "Different missing cells")
        if a is None:
            missing += 1
        else:
            max_error = max(max_error, abs(a - b))
    require(missing == 94 and max_error <= .000500000001, "Unexpected WOA CSV discrepancy")
    return dict(valid=47 * 12 * 22 - missing, missing=missing, max_abs_csv_degC=max_error)


def bracket(axis, point):
    i = bisect_left(axis, point)
    if i < len(axis) and point == axis[i]:
        return [(i, 1.)]
    require(0 < i < len(axis), "Point outside the January subset")
    f = (point - axis[i - 1]) / (axis[i] - axis[i - 1])
    return [(i - 1, 1. - f), (i, f)]


def normal(grid, lon, lat, depth):
    terms = []
    for (i, a), (j, b), (k, c) in product(bracket(grid["lon"], lon),
                                           bracket(grid["lat"], lat), bracket(grid["z"], depth)):
        t = grid["t"][k][j][i]
        require(t is not None, "Missing WOA corner with positive weight")
        terms.append(a * b * c * t)
    return math.fsum(terms)


def compare_levels(record, rebuilt, errors):
    for key in ("wmo", "cycle", "date", "lat", "lon", "cell"):
        require(rebuilt[key] == record[key], f"Wrong {key}: {record['path']}")
    for left, right in zip(record["levels"], rebuilt["levels"], strict=True):
        require((left is None) == (right is None), "Changed target availability")
        if left is None:
            continue
        require(left.keys() == right.keys() and left["source"] == right["source"],
                f"Changed bracketing levels: {record['path']}")
        for k in left.keys() - {"source"}:
            e = abs(left[k] - right[k])
            require(e <= 1e-10 * max(1, abs(right[k])), f"Changed {k}: {record['path']}")
            errors[k] = max(errors[k], e)


def statistics(data, grid, check, rebuilt=None):
    slots, errors = Counter(), Counter()
    group = defaultdict(list)
    pressures = data["pressures"]
    require(pressures == [10, 50, 100, 200, 500, 1000], "Unexpected target pressures")
    require(len({r["wmo"] for r in data["casts"]}) == 106, "Float count changed")
    for record in data["casts"]:
        cast = record
        if rebuilt is not None:
            cast = rebuilt[record["path"]]
            compare_levels(record, cast, errors)
        for p, water in zip(pressures, cast["levels"], strict=True):
            if water is None:
                slots["missing"] += 1
                continue
            src = water["source"]
            require(p == water["p"] and (len(src) == 1 or len(src) == 2 and src[1] == src[0] + 1),
                    "Bad pressure or bracket")
            slots["exact" if len(src) == 1 else "interpolated"] += 1
            anomaly = water["t90"] - normal(grid, cast["lon"], cast["lat"], water["z"])
            group[int(cast["date"][:4]), cast["cell"], p].append(dict(water, anomaly=anomaly))
    require(slots == {"exact": 487, "interpolated": 422, "missing": 33}, "Unexpected slot counts")
    areas = [math.sin(math.radians(x + 5)) - math.sin(math.radians(x)) for x in [20, 20, 25, 25]]
    results, worst = [], Counter()
    require(set(check["results"]) == {"moon-js", "moon-native", "moon-wasm-gc", "npm"},
            "Missing archived comparison")
    for p, key in product(pressures, VARIABLES):
        annual = []
        n = 0
        for year in YEARS:
            cells = [group[year, cell, p] for cell in range(4)]
            require(all(cells), "Annual estimate lacks a cell")
            n += sum(map(len, cells))
            weighted = [w * fmean(v[key] for v in cell) for w, cell in zip(areas, cells)]
            annual.append(math.fsum(weighted) / math.fsum(areas))
        for target, run in check["results"].items():
            for y, b in zip(annual, run["annual"][str(p)][key], strict=True):
                difference = abs(y - b)
                require(difference <= 1e-10 * max(1, abs(y)), f"Annual value mismatch: {target}/{p}/{key}")
                worst[key] = max(worst[key], difference)
        early, late = annual[:10], annual[10:]
        row = dict(dbar=p, field=key, n=n, early=fmean(early), late=fmean(late),
                   delta=fmean(late) - fmean(early))
        if key == "anomaly" and p == 100:
            changes = [fmean(late) - fmean(early[:i] + early[i + 1:]) for i in range(10)]
            changes += [fmean(late[:i] + late[i + 1:]) - fmean(early) for i in range(10)]
            row["leave_one_year_out"] = [min(changes), max(changes)]
        results.append(row)
    return dict(slots=slots, max_abs_source=errors if rebuilt is not None else None,
                annual_per_interface=len(results) * len(YEARS), max_abs_annual=worst, periods=results)
