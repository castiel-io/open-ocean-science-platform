"""Check eight launches against independent physical-arclength integration."""
import argparse
from collections import Counter
import json
import math
from pathlib import Path
import subprocess
import tempfile

from january_profiles import compile_reference, standards
from path_reference import R, solve
from verify_casts import ROOT, reference, sources
from verify_science import require

ROUTES = {"atlantic": [6902746, 6902757, 6902771], "pair": [6902746, 6902757],
          "arctic": [6904086, 6904087], "indian": [5904676, 5904679], "slope": [6904086]}
LIMITS = dict(x_m=2e-4, z_m=2e-4, time_s=2e-8, length_m=2e-5)


def distance(a, b):
    p, q = math.radians(a["lat"]), math.radians(b["lat"])
    h = math.sin((q - p) / 2) ** 2 + math.cos(p) * math.cos(q) * math.sin(
        math.radians(b["lon"] - a["lon"]) / 2) ** 2
    return 2 * R * math.asin(math.sqrt(h))


def check_pins(routes):
    groups = sources()
    files = groups["profiles"] | groups["transects"]
    pins = {}
    require(routes.keys() == ROUTES.keys(), "Unexpected routes")
    for name, ids in ROUTES.items():
        route = routes[name]
        require(route["slope"] == (name == "slope") and
                route["ids"] == [str(k) for k in ids] + ([None] if name == "slope" else []),
                f"Unexpected station order on {name}")
        for origin, wmo in zip(route["origins"], ids, strict=True):
            key = origin["path"]
            require(Path(key).name == f"D{wmo}_001.nc" and files[key] == origin["sha256"],
                    f"Unexpected source: {key}")
            pins[key] = files[key]
    require(len(pins) == 7, "Expected seven primary casts")
    return pins


def replace_water(routes, cache, pins):
    with tempfile.TemporaryDirectory(dir=cache) as folder:
        exe = compile_reference(cache, Path(folder))
        standards(exe)
        columns = {}
        for key, meta, status, _, layers, _, _ in reference(cache, pins, exe):
            if key[3] != 0:
                continue
            require(status == "included" and key[1:3] == (1, "A")
                    and meta["position_qc"] == meta["time_qc"] == 1, f"Unsuitable station: {key}")
            rows = [dict(z=p["z"], c=p["c"], level=p["i"],
                         gap=i > 0 and (p["i"] != layers[i - 1]["i"] + 1 or
                                        p["z"] - layers[i - 1]["z"] > 100))
                    for i, p in enumerate(layers)]
            columns[meta["wmo"]] = meta, rows
    require(len(columns) == 7, "Station count changed")
    for name, route in routes.items():
        ids = [k or route["ids"][0] for k in route["ids"]]
        s = 0.
        stamps = [columns[k][0]["juld"] for k in ids]
        require((max(stamps) - min(stamps)) * 24 <= 24, "Time span exceeds one day")
        for i, (k, cast) in enumerate(zip(ids, route["casts"], strict=True)):
            if i:
                leg = 20000 if route["slope"] else distance(columns[ids[i - 1]][0], columns[k][0])
                require(1000 <= leg <= 500000, "Excessive station separation")
                s += leg
            require(abs(s - cast["x"]) < 1e-5, f"Station separation changed: {name}")
            rows = columns[k][1]
            for a, b in zip(cast["rows"], rows, strict=True):
                require(a["level"] == b["level"] and a["gap"] == b["gap"]
                        and abs(a["z"] - b["z"]) < 1e-6 and abs(a["c"] - b["c"]) < 1e-8,
                        f"Changed water column at {k}")
            cast["rows"] = rows
    return {k: len(rows) for k, (_, rows) in columns.items()}


def compare(out, predicted, maximum):
    require(out["stop"] == predicted["stop"], "Different termination")
    for k, eps in LIMITS.items():
        delta = abs(out[k] - predicted[k])
        require(delta < eps, f"Ray mismatch for {k}: {delta} >= {eps}")
        maximum[k] = max(maximum[k], delta)


def examine(route, launch, kind, maxima):
    result = launch["stops"][kind]
    steps = [40, 20, 10] if route["slope"] else [200, 100, 50]
    require([r["step_m"] for r in result["audit"]] == steps, "Changed step audit")
    uniform = kind == "reference"
    targets = [c[0] for c in result["checkpoints"]]
    small = 5 if route["slope"] else 12.5
    fine = solve(route, launch, uniform, small, targets)
    coarse = solve(route, launch, uniform, 2 * small, targets)
    compare(coarse, fine, maxima["halving"])
    for row in result["audit"]:
        require(row["events"] == [ev["kind"] for ev in fine["events"]], "Different reflection order")
        compare(row, fine, maxima["all_steps"])
    compare(result["audit"][-1], fine, maxima["finest"])
    for a, b in zip(result["events"], fine["events"], strict=True):
        require(a["kind"] == b["kind"] and abs(a["x"] - b["x"]) < 1e-5 and
                abs(a["z"] - b["z"]) < 1e-5 and abs(a["time"] - b["time"]) < 1e-8,
                "Changed reflection")
    for a, b in zip(result["checkpoints"], fine["checkpoints"], strict=True):
        for actual, expected, key in zip(a, b, ["x_m", "z_m", "time_s"], strict=True):
            diff = abs(actual - expected)
            require(diff < LIMITS[key], f"Checkpoint mismatch: {key}")
            maxima["checkpoints"][key] = max(maxima["checkpoints"][key], diff)
    return fine


def verify(data, cache):
    routes, launches = data["routes"], data["runs"]
    pins = check_pins(routes)
    expected = {("atlantic", 1000, 3, 433962), ("pair", 1000, 3, 211787),
                ("arctic", 200, 0, 74785), ("arctic", 300, 0, 74785),
                ("indian", 300, 0, 179286), ("indian", 1000, 3, 179286),
                ("slope", 100, 5, 8000), ("slope", 100, 5, 20000)}
    require(len(launches) == 8 and expected ==
            {(l["id"], l["source"], l["angle"], round(l["range"])) for l in launches},
            "Changed launch cases")
    stations = replace_water(routes, cache, pins) if cache else None
    maxima = {k: Counter() for k in ("finest", "all_steps", "halving", "checkpoints")}
    outcomes, cases = Counter(), []
    for launch in launches:
        route = routes[launch["id"]]
        a, b = (examine(route, launch, k, maxima) for k in ("variable", "reference"))
        for path in (a, b):
            outcomes[path["stop"]] += 1
            outcomes["checkpoints"] += len(path["checkpoints"])
            outcomes["reflections"] += len(path["events"])
        differences = dict(time_delta_s=a["time_s"] - b["time_s"], depth_delta_m=a["z_m"] - b["z_m"],
                           constant_1500_bias_m=1500 * a["time_s"] - launch["range"],
                           reference_speed_bias_m=launch["range"] * (a["time_s"] / b["time_s"] - 1))
        for key, value in differences.items():
            available = a["stop"] == "range" and (b["stop"] == "range" or key == "constant_1500_bias_m")
            got = launch["comparison"][key]
            require(abs(got - value) < (4e-8 if key == "time_delta_s" else 4e-4)
                    if available else got is None, f"Unexpected comparison for {key}")
        cases.append(dict(route=launch["id"], depth_m=launch["source"], angle_deg=launch["angle"],
                          end_m=launch["range"], stops=[a["stop"], b["stop"]],
                          comparison=launch["comparison"]))
    require(outcomes == {"range": 13, "gap": 1, "coverage": 2, "reflections": 2, "checkpoints": 98},
            f"Changed path coverage: {outcomes}")
    return dict(verified_source_levels=stations, audit=outcomes, max_abs=maxima, cases=cases)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, help="Rebuild water columns from the verify_casts cache")
    args = parser.parse_args()
    actual = subprocess.check_output(["node", "scripts/path_cases.mjs"], cwd=ROOT, timeout=90)
    print(json.dumps(verify(json.loads(actual), args.cache), indent=2, allow_nan=False))
