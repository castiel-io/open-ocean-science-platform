"""Flat, parallel reflectors. Unfold each receiver image and fold its crossings."""
from collections import Counter
from itertools import pairwise
import json
import math
import random
import subprocess

from verify_science import require


def scenarios():
    yield 100, 30, 1000, 1500, -12, 12, 4, (.5, 1, 3), 67, [10, 30, 70]
    yield 100, 30, 100, 1500, -10, 10, 4, (0, 1, 3), 40.05, [5, 20, 30, 46, 80]
    for order in (0, 1):
        yield 100, 50, 100, 1500, -45, -45, order, (0, 1, 3), None, [50]
    yield 100, 50, 100, 1500, -90, 90, 16, (.5, 1, 3), None, [.001, 50, 99.999]
    yield 12000, 11999.999, 100000, 1900, -90, 90, 16, (1000, 120, 120), 50, [.001, 11999.999]
    yield 1, .001, 1, 1200, -90, 90, 16, (0, 0, 0), 0, [.001, .5, .999]
    rng = random.Random(45)
    for i in range(25):
        h = rng.randint(100, 12000)
        a, b = sorted(rng.sample(range(-89, 90), 2)) if i % 2 else (-90, 90)
        yield (h, rng.randrange(1, h), rng.randint(1, 100000), rng.randint(1200, 1900),
               a, b, rng.randint(0, 16), [8 * rng.random() for _ in range(3)],
               rng.randint(75, 300), sorted(rng.sample(range(1, h), 11)))


def ray(h, z, x, c, costs, receiver, order):
    image = order * h + (h - receiver if order % 2 else receiver)
    tilt = math.degrees(math.atan2(image - z, x))
    steps = range(1, order + 1) if order > 0 else range(0, order, -1)
    path = [(0, z)]
    for n in steps:
        path.append((x * (n * h - z) / (image - z), h * (n % 2)))
    path.append((x, receiver))
    segments = [math.dist(a, b) for a, b in pairwise(path)]
    length = math.fsum(segments)
    sea = sum(depth == 0 for _, depth in path[1:-1])
    bed = abs(order) - sea
    spread = 20 * math.log10(length)
    reflect = costs[1] * sea + costs[2] * bed
    absorb = costs[0] * length / 1000
    return dict(image=order, launch_deg=tilt, arrival_deg=(-1 if order % 2 else 1) * tilt,
                time_s=length / c, length_m=length, surface_hits=sea, bottom_hits=bed,
                spreading_db=spread, absorption_db=absorb, reflection_db=reflect,
                loss_db=math.fsum((spread, reflect, absorb)),
                contacts=[dict(range_m=d, depth_m=v, time_s=math.fsum(segments[:i]) / c)
                          for i, (d, v) in enumerate(path[1:-1], 1)])


def check_fields(row, expected, errors):
    for key, value in expected.items():
        if isinstance(value, float):
            difference = abs(row[key] - value)
            require(math.isclose(row[key], value, rel_tol=4e-13, abs_tol=1e-8),
                    f"{key}: {row[key]} vs {value}")
            errors[key] = max(errors[key], difference)
        else:
            require(row[key] == value and isinstance(row[key], bool) == isinstance(value, bool),
                    f"Unexpected {key}: {row[key]} vs {value}")


def receiver_check(case, row, depth, stats, errors):
    h, source, distance, c, low, high, order, costs, limit, _ = case

    def at(n):
        return ray(h, source, distance, c, costs, depth, n)

    paths = [at(n) for n in range(-order, order + 1)]
    audible = [r for r in paths if low - 1e-10 <= r["launch_deg"] <= high + 1e-10]
    # The two image sequences are monotone in elevation on each side.
    unknown = at(order + 1)["launch_deg"] <= high + 1e-10 or at(-order - 1)["launch_deg"] >= low - 1e-10
    losses = [r["loss_db"] for r in audible]
    times = [r["time_s"] for r in audible]
    ok = losses and (limit is None or min(losses) <= limit + 1e-10)
    label = "in_fan" if ok else "order_limit" if unknown else "above_limit" if losses else "outside_fan"
    check_fields(row, dict(kind="receiver", depth_m=depth, coverage=label, higher_orders_possible=unknown,
                           best_loss_db=min(losses, default=None),
                           spread_s=max(times) - min(times) if times else None), errors)
    stats[label] += 1
    stats["receivers"] += 1
    actual = row["arrivals"]
    require(all(a["time_s"] <= b["time_s"] + 1e-12 for a, b in pairwise(actual)), "Unsorted times")
    for observed, expected in zip(sorted(actual, key=lambda v: v["image"]), audible, strict=True):
        for given, target in zip(observed["contacts"], expected.pop("contacts"), strict=True):
            check_fields(given, target, errors)
            stats["contacts"] += 1
        check_fields(observed, expected, errors)
        stats["arrivals"] += 1


def arguments(case):
    h, source, distance, c, low, high, order, costs, limit, depths = case
    options = dict(channel=(h, source, distance, c), depths=depths, fan=(low, high),
                   reflections=[order], loss=costs)
    if limit is not None:
        options["limit-db"] = [limit]
    return [f"--{flag}=" + ",".join(map(str, values)) for flag, values in options.items()]


def run_mirrors(command):
    stats, errors = Counter(), Counter()
    for case in scenarios():
        h, source, distance, c, low, high, order, costs, limit, depths = case
        data = subprocess.check_output([*command, *arguments(case)], timeout=30)
        header, *rows = map(json.loads, data.splitlines())
        check_fields(header, dict(kind="flat_channel", water_m=h, source_m=source, range_m=distance,
                                  speed_m_s=c, min_deg=low, max_deg=high, reflections=order,
                                  absorption_db_km=costs[0], surface_db=costs[1], bottom_db=costs[2],
                                  limit_db=limit), errors)
        for row, depth in zip(rows, depths, strict=True):
            receiver_check(case, row, depth, stats, errors)
        stats["cases"] += 1
    for position, value in enumerate(("100,0,1000,1500", "10,30,30", "70,10", "17", "0,-1,0", "NaN")):
        args = arguments(next(scenarios()))
        args[position] = args[position].split("=")[0] + "=" + value
        proc = subprocess.run([*command, *args], capture_output=True, timeout=30)
        require(proc.returncode != 0 and b'"kind"' not in proc.stdout, f"Accepted {args[position]}")
        stats["rejected"] += 1
    require(stats == Counter(cases=32, receivers=293, arrivals=2902, contacts=16350, in_fan=98,
                             outside_fan=18, above_limit=23, order_limit=154, rejected=6),
            f"Changed path counts: {stats}")
    return dict(counts=stats, max_abs=errors)
