"""Audit every published core profile and level, including rejected slots."""
import argparse
from collections import Counter
import hashlib
from itertools import pairwise
import json
import math
from pathlib import Path
import subprocess
import tempfile

from bgc_io import Classic
from january_profiles import compile_reference, evaluate, standards
from january_selection import PATTERN
from verify_regional import DATA, ROOT, stage
from verify_science import PINS, require

# files, profiles, accepted levels, missing, QC, usable columns, MLD, heat
COUNTS = {"nine": (9, 14, 1734, 860, 49, 10, 10, 10),
          "profiles": (30, 38, 3067, 1046, 53, 31, 27, 23),
          "transects": (3, 6, 763, 522, 0, 4, 4, 2),
          "nearby": (20, 20, 6270, 17, 1, 20, 20, 16)}
FIELDS = {"s": "sa_g_kg", "t": "ct_c", "rho": "rho_kg_m3", "sigma": "sigma0_kg_m3",
          "c": "speed_m_s", "z": "depth_m"}


def sources():
    groups = {"nine": {path: sha for path, sha in PINS.items() if "/" in path}}
    for group in ("profiles", "transects", "nearby"):
        rows = json.loads((DATA / (group + ".json")).read_bytes())
        groups[group] = {r["path"]: r["sha256"] for r in rows}
        require(len(groups[group]) == len(rows), "Duplicate public row")
    files = {}
    for name, pins in groups.items():
        require(len(pins) == COUNTS[name][0], "Unexpected group size")
        for path, digest in pins.items():
            require(PATTERN.fullmatch(path), f"Unexpected file ID {path}")
            require(files.setdefault(Path(path).name, (path, digest)) == (path, digest),
                    f"Conflicting source for {path}")
    return groups


def decode(blob):
    """Read profile 0 and all companion profiles. All pinned values are unpacked."""
    container = Classic(blob)
    variables = ["PRES_ADJUSTED", "TEMP_ADJUSTED", "PSAL_ADJUSTED"]
    n = container.read("DATA_MODE")[0][0]
    for i in range(n):
        def column(name):
            shape, values = container.read(name)
            require(shape[0] == n, f"Unexpected profile axis in {name}")
            width = math.prod(shape[1:])
            return values[width * i:width * (i + 1)]

        meta = dict(profile=i, wmo=column("PLATFORM_NUMBER").strip(" \0"),
                    cycle=column("CYCLE_NUMBER")[0], direction=column("DIRECTION"),
                    mode=column("DATA_MODE"), juld=column("JULD")[0], lat=column("LATITUDE")[0],
                    lon=column("LONGITUDE")[0], time_qc=int(column("JULD_QC")),
                    position_qc=int(column("POSITION_QC")))
        arrays = [column(k + suffix) for suffix in ("", "_QC", "_ERROR") for k in variables]
        meta["slots"] = len(arrays[0])
        if meta["mode"] != "D":
            yield meta, "excluded_mode", []
            continue
        require(meta["position_qc"] == 1 and meta["time_qc"] in (1, 8)
                and abs(meta["lat"]) <= 90 and abs(meta["lon"]) <= 180
                and abs(meta["juld"]) < 99999, "The core sample changed position or time QC")
        rows = []
        for row in zip(*arrays, strict=True):
            p, t, sp = row[:3]
            if 99999 in row[:3]:
                reason = "missing"
            elif row[3:6] != ("1", "1", "1"):
                reason = "qc"
            elif not (0 <= p <= 10000 and -2.5 <= t <= 40 and 2 <= sp <= 41):
                reason = "range"
            elif not all(0 <= v < 99999 for v in row[6:]):
                reason = "uncertainty"
            else:
                reason = "level"
            rows.append((reason, row[:3] + row[6:]))
        status = "included" if any(k == "level" for k, _ in rows) else "no_eligible_data"
        yield meta, status, rows


def integrals(rows):
    """Separate mixed-layer and heat coverage. Interpolate rho*CT as a product."""
    z0 = None
    crossed, heat, depth = None, [], 10.
    for a, b in pairwise(rows):
        za, zb = a["z"], b["z"]
        require(zb > za, "Non-increasing depth")
        if zb <= 10:
            continue
        if za > depth or zb - za > 100 or b["i"] != a["i"] + 1:
            break

        def lerp(x, y, z):
            return x + (z - za) / (zb - za) * (y - x)

        if z0 is None:
            z0 = lerp(a["sigma"], b["sigma"], 10) + .03
        if crossed is None and a["sigma"] < z0 <= b["sigma"]:
            crossed = za + (zb - za) * (z0 - a["sigma"]) / (b["sigma"] - a["sigma"])
        if za < 700:
            lo, hi = max(za, 10), min(zb, 700)
            first, last = a["rho"] * a["t"], b["rho"] * b["t"]
            heat.append((hi - lo) * lerp(first, last, (lo + hi) / 2))
        depth = zb
    return crossed, 3991.86795711963 * math.fsum(heat) if depth >= 700 else None


def reference(cache, pins, exe):
    casts, inputs = {}, []
    for path, digest in pins.items():
        blob = (cache / Path(path).name).read_bytes()
        require(hashlib.sha256(blob).hexdigest() == digest, f"Changed file: {path}")
        for meta, status, rows in decode(blob):
            key = (meta["wmo"], meta["cycle"], meta["direction"], meta["profile"])
            require(key not in casts and meta["wmo"] == path.split("/")[1], f"Bad cast ID in {path}")
            casts[key] = meta, status, rows
            for kind, (p, t, sp, *_) in rows:
                if kind == "level":
                    inputs.append((2, sp, t, p, meta["lon"], meta["lat"]))
    water = iter(evaluate(exe, inputs))
    for key, (meta, status, rows) in casts.items():
        layers, qc = [], {}
        for i, (kind, values) in enumerate(rows):
            if kind == "level":
                state = next(water)
                require(state, f"75-term funnel exceeded: {key} level {i}")
                layers.append(dict(state, i=i, p=values[0], t90_input=values[1], sp=values[2]))
            qc[i] = kind, values
        mld, heat = integrals(layers)
        yield key, meta, status, qc, layers, mld, heat


def audit(cache, pins, exe, command):
    process = subprocess.run(["node", command, "--levels", "--atlas", cache,
                              *(cache / Path(p).name for p in pins)], capture_output=True,
                             check=True, text=True, encoding="utf-8", timeout=90)
    records = {}
    for line in process.stdout.splitlines():
        record = json.loads(line)
        key = tuple(record[k] for k in ("wmo", "cycle", "direction", "profile"))
        index = key, record.get("level")
        require(index not in records, f"Duplicate slot {index}")
        records[index] = record
    counts, errors, approximation = Counter(files=len(pins)), Counter(), Counter()
    for key, meta, status, qc, layers, mld, heat in reference(cache, pins, exe):
        summary = records.pop((key, None))
        require(summary["kind"] == "profile" and summary["status"] == status and
                all(v == summary[k] for k, v in meta.items()), f"Wrong profile: {key}")
        counts["profiles"] += 1
        counts[status] += 1
        counts["usable"] += int(len(layers) >= 2)
        require(summary["accepted"] == len(layers), f"Wrong level count: {key}")
        valid = {v["i"]: v for v in layers}
        for i, (kind, values) in qc.items():
            output = records.pop((key, i))
            counts[kind] += 1
            if kind != "level":
                require(output["kind"] == "rejected" and output["reason"] == kind,
                        f"Wrong QC: {key} level {i}")
                continue
            inputs = ("p_dbar", "t90_c", "sp", "p_error", "t_error", "sp_error")
            require(output["kind"] == "level" and tuple(output[k] for k in inputs) == values,
                    f"Wrong measured input: {key} level {i}")
            for short, name in FIELDS.items():
                difference = abs(valid[i][short] - output[name])
                require(difference <= (1e-6 if short == "z" else 1e-8), f"{key} level {i}: {name}")
                errors[name] = max(errors[name], difference)
            for field in ("rho", "c"):
                diff = abs(valid[i][field] - valid[i]["exact_" + field])
                require(math.isfinite(diff), "Non-finite Gibbs comparison")
                approximation[field] = max(approximation[field], diff)
        for name, expected, eps in (("mld_m", mld, 1e-5), ("heat_j_m2", heat, 1)):
            require((summary[name] is None) == (expected is None), f"Wrong {name} coverage: {key}")
            if expected is not None:
                counts[name] += 1
                difference = abs(expected - summary[name])
                require(difference <= eps, f"{name} differs for {key}")
                errors[name] = max(errors[name], difference)
    require(not records, "Unmatched MoonBit output")
    return dict(counts=counts, max_abs=errors, max_75_term_vs_gibbs=approximation)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, default=ROOT / "_build/science")
    parser.add_argument("--download", action="store_true")
    args = parser.parse_args()
    cache = args.cache.resolve()
    command = ROOT / "_build/js/release/build/cmd/argo/argo.js"
    require(command.is_file(), "Run moon build cmd/argo --target js --release --frozen first")
    groups = sources()
    requests = dict(PINS)
    for pins in groups.values():
        requests.update(pins)
    stage(cache, requests, args.download)
    result = {}
    with tempfile.TemporaryDirectory(dir=cache) as folder:
        exe = compile_reference(cache, Path(folder))
        result["standards"] = standards(exe)
        for name, pins in groups.items():
            result[name] = audit(cache, pins, exe, command)
            keys = ("files", "profiles", "level", "missing", "qc", "usable", "mld_m", "heat_j_m2")
            require(tuple(result[name]["counts"][k] for k in keys) == COUNTS[name],
                    f"Coverage changed: {name} {result[name]['counts']}")
    print(json.dumps(result, indent=2, allow_nan=False))


if __name__ == "__main__":
    main()
