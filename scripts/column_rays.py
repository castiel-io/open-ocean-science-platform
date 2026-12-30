"""Independent Snell-law integrals in a sound column with piecewise linear c(z)."""
import csv
from collections import Counter
from itertools import pairwise
import json
import math
from pathlib import Path
import subprocess
import tempfile

from verify_science import require

# Source level, bottom depth, launch angle, requested horizontal span, event limit
CHANNELS = [(45, 1300, 3, 80000, 12), (45, 1300, -3, 80000, 4),
            (45, 1300, -3, 80000, 12), (44, 1500, 2, 95000, 10),
            (45, 1300, 3, 2100, 5), (45, 1300, 3, 16500, 5),
            (45, 1300, -10, 100000, 32)]
SYNTHETIC = [(1, 0, 1500), (2, 30, 1496), (3, 100, 1498), (4, 165, 1503)]
LIMIT = dict(range_m=3e-5, depth_m=5e-6, time_s=4e-8, incident_deg=1e-8, outgoing_deg=1e-8,
             critical_speed_m_s=1e-8, speed_m_s=1e-8, one_way_s=1e-10, two_way_s=2e-10,
             effective_speed_m_s=2e-7, bias_at_1500_m=1e-7, source_m=1e-7)


def compare(actual, expected, errors):
    for field, target in expected.items():
        if field in LIMIT:
            delta = abs(actual[field] - target)
            require(delta <= LIMIT[field], f"{field} outside tolerance: {delta}")
            errors[field] = max(delta, errors[field])
        else:
            require(actual[field] == target, f"{field}: {actual[field]} vs {target}")


def vertical(column):
    # Integrate slowness analytically. The ten columns in this batch all cover 10..1000 m.
    pieces = []
    for (i, z, c), (j, u, v) in pairwise(column):
        a, b = max(10, z), min(1000, u)
        if a >= b:
            continue
        require(j == i + 1 and u - z <= 100, "Gap inside the vertical interval")
        slope = (v - c) / (u - z)
        first = c + (a - z) * slope
        pieces.append(math.log1p((b - a) * slope / first) / slope if slope else (b - a) / first)
    require(column[0][1] <= 10 and column[-1][1] >= 1000, "Incomplete vertical interval")
    t = math.fsum(pieces)
    return dict(one_way_s=t, two_way_s=2 * t, effective_speed_m_s=990 / t,
                bias_at_1500_m=1500 * t - 990)


def trace(column, source, angle, bed=math.inf, span=math.inf, cap=0):
    """March between level, boundary and turning events using the elevation angle."""
    _, z, c = column[source]
    k = c / math.cos(math.radians(angle))
    sign = 1 if angle > 0 else -1
    x = t = 0.
    vertices = 1
    events = []
    while True:
        # Search anew from the current depth, including after an interior reflection.
        pos = range(len(column)) if sign > 0 else reversed(range(len(column)))
        at = next((i for i in pos if (column[i][1] - z) * sign > 0), None)
        if at is None:
            stop = "profile_edge" if cap else "edge"
            break
        i, za, ca = column[at - sign]
        j, zb, cb = column[at]
        if abs(j - i) != 1 or abs(zb - za) > 100:
            stop = "profile_gap" if cap else "gap"
            break
        g = (cb - ca) / (zb - za)
        end = min(bed, zb)
        speed = ca + g * (end - za)
        event = None
        if speed > k:
            end, speed, event = za + (k - ca) / g, k, "turn"
        elif end == bed:
            event = "bottom"
        elif end == 0 and cap:
            event = "surface"
        q0 = math.acos(min(1, c / k))
        q1 = math.acos(min(1, speed / k))
        if g:
            dx = k * (math.sin(q0) - math.sin(q1)) / (sign * g)
        else:
            dx = abs(end - z) / math.tan(q0)
        require(dx > 0, "Non-positive arc")
        reached = x + dx > span
        if reached:
            dx = span - x
            if g:
                q1 = math.asin(math.sin(q0) - sign * g * dx / k)
                speed = k * math.cos(q1)
                end = za + (speed - ca) / g
            else:
                end = z + dx * sign * math.tan(q0)
        # Integral of sec(q) dq, evaluated independently of the production arc formula.
        if g:
            t += (math.asinh(math.tan(q0)) - math.asinh(math.tan(q1))) / (sign * g)
        else:
            t += math.hypot(dx, end - z) / c
        z, c, x = end, speed, x + dx
        vertices += 1
        if reached:
            stop = "range"
            break
        if event:
            if not cap:
                stop = event
                break
            incidence = sign * math.degrees(q1)
            events.append(dict(type=event, range_m=x, depth_m=z, speed_m_s=c,
                               incident_deg=incidence, outgoing_deg=-incidence, time_s=t))
            sign = -sign
            if len(events) == cap:
                stop = "event_limit"
                break
    result = dict(stop=stop, range_m=x, depth_m=z, time_s=t)
    if not cap:
        result["vertices"] = vertices
    return result, events, k


def channels(root, command):
    errors, stats = Counter(), Counter()
    profile = root / "docs/argo-5900400.csv"
    with profile.open(encoding="utf-8") as f:
        water = [(int(v["level_index"]), float(v["depth_m"]), float(v["sound_m_s"]))
                 for v in csv.DictReader(f)]
    with tempfile.TemporaryDirectory(dir=root / "_build") as folder:
        other = Path(folder) / "channel.csv"
        with other.open("w", encoding="ascii", newline="") as f:
            csv.writer(f).writerows([("level", "depth_m", "speed_m_s"), *SYNTHETIC])
        for config in CHANNELS + [(3, 145, a, 50000, 30) for a in (-9, 8, -5, 3)]:
            level, bed, angle, length, cap = config
            path, col = (other, SYNTHETIC) if bed == 145 else (profile, water)
            start = next(i for i, row in enumerate(col) if row[0] == level)
            end, contacts, critical = trace(col, start, angle, bed, length, cap)
            args = [*command, f"--channel={bed},{level},{length},{cap}", f"--angle={angle}", path]
            actual = json.loads(subprocess.check_output(args, timeout=30))
            compare(actual, dict(end, kind="channel", source_level=level, water_m=bed,
                                 source_m=col[start][1], angle_deg=angle, critical_speed_m_s=critical), errors)
            for event, ref in zip(actual["events"], contacts, strict=True):
                compare(event, ref, errors)
                stats[ref["type"]] += 1
                stats["events"] += 1
            stats[end["stop"]] += 1
            stats["scenarios"] += 1
    require(stats["events"] == 141 and stats["scenarios"] == 11, f"Changed channel cases: {stats}")
    return dict(counts=stats, max_abs=errors)


def branches(command, cache, paths, columns):
    stats, errors = Counter(), Counter()
    require(len(columns) == 10, "Expect ten usable casts")
    for angle in (1, 2, 3, 5, 10):
        data = subprocess.check_output([*command, f"--path=10,1000,{angle}", "--atlas", cache,
                                        *paths], timeout=60)
        seen = set()
        for output in map(json.loads, data.splitlines()):
            if output["kind"] != "science":
                continue
            key = tuple(output[k] for k in ("wmo", "cycle", "direction", "profile"))
            require(key not in seen, f"Duplicate {key}")
            seen.add(key)
            column = columns[key]
            source = min(range(len(column)), key=lambda i: column[i][2])
            level, depth, sound = column[source]
            compare(output["minimum"], dict(level=level, depth_m=depth, speed_m_s=sound), errors)
            compare(output["vertical"], vertical(column), errors)
            rays, pair = output["rays"], []
            for side, direction in (("upper", -1), ("lower", 1)):
                ref, _, k = trace(column, source, angle * direction)
                compare(rays, dict(critical_speed_m_s=k), errors)
                compare(rays[side], ref, errors)
                pair.append(ref)
                stats[ref["stop"]] += 1
                stats["vertices"] += ref["vertices"]
            if all(x["stop"] == "turn" for x in pair):
                compare(rays["cycle"], {k: 2 * sum(v[k] for v in pair) for k in ("range_m", "time_s")}, errors)
                stats["cycles"] += 1
            else:
                require(rays["cycle"] is None, "Incomplete cycle")
        require(seen == columns.keys(), "Different set of casts")
    require(stats == Counter(turn=83, edge=17, cycles=36, vertices=2841),
            f"Changed branch coverage: {stats}")
    return dict(counts=stats, max_abs=errors)
