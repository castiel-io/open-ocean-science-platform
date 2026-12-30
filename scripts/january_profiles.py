"""Rebuild primary Argo casts independently of the Tethys readers."""
from bisect import bisect_left
from collections import Counter
from datetime import datetime, timedelta
import hashlib
import math
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

from bgc_io import Classic
from verify_science import PINS, require

FIELDS = dict(s="sa_from_sp", t="ct_from_t", z="z_from_p", t90="t_from_ct",
              rho="rho", sigma="sigma0", c="sound_speed", alpha="alpha", beta="beta")


def compile_reference(cache, work):
    for name, digest in PINS.items():
        if "/" not in name:
            blob = (cache / name).read_bytes()
            require(hashlib.sha256(blob).hexdigest() == digest, f"Changed GSW-C file {name}")
            (work / name).write_bytes(blob)
    target = "january_reference.c"
    shutil.copyfile(Path(__file__).with_name(target), work / target)
    sources = [target, "gsw_oceanographic_toolbox.c", "gsw_saar.c"]
    if sys.platform == "win32":
        exe = work / "january.exe"
        cmd = ["cl", "/nologo", "/O2", "/fp:precise", "/TP", "/EHsc",
               "/D_CRT_SECURE_NO_WARNINGS", *sources, "/Fe:january.exe"]
    else:
        exe = work / "january"
        cmd = ["cc", "-O2", "-ffp-contract=off", *sources, "-lm", "-o", "january"]
    require(shutil.which(cmd[0]), f"Compiler required: {cmd[0]}")
    subprocess.run(cmd, cwd=work, stdout=sys.stderr, check=True, timeout=180)
    return exe


def evaluate(exe, samples):
    text = "".join(" ".join(map(str, row)) + "\n" for row in samples)
    lines = subprocess.check_output([exe], cwd=exe.parent, input=text, encoding="ascii",
                                    timeout=120).splitlines()
    require(len(lines) == len(samples), "Incomplete reference output")
    rows = []
    for sample, line in zip(samples, lines, strict=True):
        fields = [*FIELDS, "exact_rho", "exact_c"] if sample[0] == 2 else FIELDS
        rows.append(None if line == "outside" else dict(zip(fields, map(float, line.split()), strict=True)))
    return rows


def standards(exe):
    text = (exe.parent / "gsw_check_data.h").read_text(encoding="utf-8")

    def series(key):
        match = re.search(r"\b" + key + r"\[\d+\]\s*=\s*\{([^}]+)", text)
        return list(map(float, match[1].strip().rstrip(",").split(",")))

    limits = {k: float(re.search(r"#define\s+" + v + r"_ca\s+(\S+)", text)[1])
              for k, v in FIELDS.items()}
    columns = [series(k) for k in ("sp", "t", "p", *FIELDS.values())]
    lon, lat = series("long_cast"), series("lat_cast")
    inputs, expected = [], []
    for i, row in enumerate(zip(*columns, strict=True)):
        if any(abs(x) > 1e10 for x in row):
            continue
        inputs.append((0, *row[:3], lon[i // 45], lat[i // 45]))
        values = dict(zip(FIELDS, row[3:], strict=True))
        values["z"] *= -1
        expected.append(values)
    require(len(inputs) == 98, "Expected 98 GSW-C reference points")
    errors = Counter()
    for row, ref in zip(evaluate(exe, inputs), expected, strict=True):
        require(row, "Reference point outside the GSW funnel")
        for k in FIELDS:
            error = abs(row[k] - ref[k])
            require(error <= limits[k], f"GSW-C reference mismatch: {k}, {error}")
            errors[k] = max(errors[k], error)
    return dict(points=len(inputs), max_abs=errors, tolerance=limits)


def read_cast(raw, path):
    """Only the fixed, SHA-256-pinned classic arrays in this sample."""
    file = Classic(raw)

    def first(key):
        shape, values = file.read(key)
        return values[:math.prod(shape[1:])]

    def text(key):
        return first(key).strip(" \0")

    wmo = text("PLATFORM_NUMBER")
    cycle = int(first("CYCLE_NUMBER")[0])
    require(path.split("/")[1] == wmo and Path(path).name == f"D{wmo}_{cycle:03}.nc",
            f"Unexpected station identity for {path}")
    require(text("DATA_MODE") == "D" and text("DIRECTION") == "A", f"Unexpected mode: {path}")
    if text("POSITION_QC") != "1" or text("JULD_QC") != "1":
        return None, []
    lat, lon = first("LATITUDE")[0], first("LONGITUDE")[0]
    day = datetime(1950, 1, 1) + timedelta(days=first("JULD")[0])
    require(-70 <= lon < -50 and 20 <= lat < 30 and day.month == 1, f"Outside sample: {path}")
    meta = dict(wmo=wmo, cycle=cycle, date=day.date().isoformat(), lat=lat, lon=lon,
                cell=int(lon >= -60) + 2 * int(lat >= 25))
    variables = ["PRES_ADJUSTED", "TEMP_ADJUSTED", "PSAL_ADJUSTED"]
    arrays = [first(k + suffix) for suffix in ("", "_QC", "_ERROR") for k in variables]
    knots = []
    for i, row in enumerate(zip(*arrays, strict=True)):
        p, temp, sp = row[:3]
        if row[3:6] != ("1", "1", "1") or not all(0 <= v < 99999 for v in row[6:]):
            continue
        # The physical ranges also exclude the 99999 fill values in these pins.
        if 0 <= p <= 10000 and -2.5 <= temp <= 40 and 2 <= sp <= 41:
            knots.append((i, (0, sp, temp, p, lon, lat)))
    return meta, knots


def interpolate(knots, pressure):
    j = bisect_left(knots, pressure, key=lambda row: row[0])
    if j == len(knots):
        return None
    p, i, water = knots[j]
    if p == pressure:
        return [i], water["s"], water["t"]
    if not j:
        return None
    start, first, left = knots[j - 1]
    if first + 1 != i or water["z"] - left["z"] > 100:
        return None
    f = (pressure - start) / (p - start)
    sa, ct = (left[k] + f * (water[k] - left[k]) for k in ("s", "t"))
    return [first, i], sa, ct


def independently_rebuild(cache, trials, pressures):
    # Derive eligibility before examining any decision or published target value.
    with tempfile.TemporaryDirectory(dir=cache) as folder:
        exe = compile_reference(cache, Path(folder))
        report = {"standards": standards(exe)}
        data, reasons, samples = {}, {}, []
        for path, digest in trials.items():
            raw = (cache / Path(path).name).read_bytes()
            require(hashlib.sha256(raw).hexdigest() == digest, f"Input changed: {path}")
            meta, rows = read_cast(raw, path)
            if meta is None:
                reasons[path] = "time_or_position"
                continue
            data[path] = meta, rows
            samples.extend(row for _, row in rows)
        source = iter(evaluate(exe, samples))
        casts, queries, keys, counts = {}, [], [], {}
        for path, (meta, rows) in data.items():
            knots = []
            for i, (_, _, _, p, _, _) in rows:
                water = next(source)
                if water is not None:
                    require(not knots or p > knots[-1][0], f"Non-increasing pressure in {path}")
                    knots.append((p, i, water))
            counts[path] = len(knots)
            casts[path] = dict(meta, levels=[None] * len(pressures))
            for j, pressure in enumerate(pressures):
                target = interpolate(knots, pressure)
                if target:
                    indices, sa, ct = target
                    queries.append((1, sa, ct, pressure, meta["lon"], meta["lat"]))
                    keys.append((path, j, pressure, indices))
        for key, water in zip(keys, evaluate(exe, queries), strict=True):
            if water:
                path, j, p, indices = key
                casts[path]["levels"][j] = dict(water, p=p, source=indices)
        for path, cast in casts.items():
            reasons[path] = "accepted" if any(cast["levels"]) else "no_target_level"
        report["eligible_source_levels"] = sum(counts[k] for k in casts if reasons[k] == "accepted")
        require(report["eligible_source_levels"] == 55732, "Source level count changed")
        return reasons, {k: v for k, v in casts.items() if reasons[k] == "accepted"}, report
