"""Reconstruct the January sampling order before consulting any temperatures."""
from collections import Counter, defaultdict
import csv
from datetime import datetime
import gzip
import hashlib
from pathlib import Path
import re

from verify_science import require

MANIFEST = "c185707c43f40bdf140a5aca0076a283c6be3eb6d8a63ace0c7e1476fa97590f"
INDEX = "583b7f49bb82a7141672314f09de5c7198a0781aa461ecff571d7ec007810897"
PATTERN = re.compile(r"[a-z0-9]+/([0-9]+)/profiles/D\1_[0-9]+\.nc")
YEARS = range(2005, 2025)
BOXES = [(-65, 20, 10, 5), (-65, 20, 10, 10), (-65, 20, 15, 10), (-70, 20, 20, 10)]


def inventory(path):
    raw = path.read_bytes().replace(b"\r\n", b"\n")
    require(hashlib.sha256(raw).hexdigest() == MANIFEST, "Changed January selection manifest")
    candidates, pins, decisions, rounds = {}, {}, {}, {}
    for row in csv.DictReader(raw.decode("ascii").splitlines()):
        name = row["path"]
        match = PATTERN.fullmatch(name)
        require(match and name not in candidates, "Unexpected or duplicate profile ID")
        year, cell, distance = int(row["year"]), int(row["cell"]), int(row["seconds_from_midpoint"])
        require(year in YEARS and cell in range(4) and 0 <= distance <= 31 * 43200,
                f"Unexpected sampling key: {name}")
        candidates[name] = year, cell, distance
        if row["round"]:
            require(row["decision"] in ("accepted", "time_or_position", "no_target_level")
                    and re.fullmatch("[a-f0-9]{64}", row["sha256"]), f"Incomplete trial: {name}")
            pins[name], decisions[name] = row["sha256"], row["decision"]
            rounds[name] = int(row["round"])
        else:
            require(not row["sha256"] and not row["decision"], "Decision on an untried profile")
    require(len(candidates) == 1756 and len(pins) == len({Path(k).name for k in pins}) == 227,
            "Missing IDs or filename collision")
    return candidates, pins, decisions, rounds


def select(candidates, decisions, coverage):
    # Apply the remaining quota to *each round*. Filling a cell completely
    # before proceeding to the next cell can change cross-cell eligibility.
    groups = defaultdict(lambda: defaultdict(list))
    for path, (year, cell, delta) in candidates.items():
        groups[year, cell][path.split("/")[1]].append((delta, path))
    require(len(groups) == 80, "Missing year-cell")
    expected = {(r["year"], r["cell"]): (r["candidates"], r["profiles"]) for r in coverage}
    require(len(coverage) == 80 and expected == {
        k: (len(g), sum(map(len, g.values()))) for k, g in groups.items()
    }, "Year-cell candidate counts disagree")
    order = sorted(groups, key=lambda k: (k[0], len(groups[k]), k[1]))
    ranks = {k: sorted(groups[k], key=lambda w: hashlib.sha256(
        f"{k[0]}.{k[1]}.{w}".encode("ascii")).digest()) for k in order}
    tried, accepted, rounds, history = defaultdict(set), Counter(), {}, []
    while True:
        before = len(rounds)
        for year, cell in order:
            key = year, cell
            remaining = [w for w in ranks[key] if w not in tried[year]]
            for wmo in remaining[:2 - accepted[key]]:
                tried[year].add(wmo)
                _, path = min(groups[key][wmo])
                require(path in decisions, f"Missing trial for independently ranked file {path}")
                rounds[path] = len(history) + 1
                if decisions[path] == "accepted":
                    accepted[key] += 1
        if len(rounds) == before:
            break
        history.append([len(rounds), sum(accepted.values())])
    require(history == [[160, 113], [207, 145], [220, 154], [223, 155], [225, 155], [227, 157]],
            "Unexpected recovery rounds")
    require(Counter(decisions.values()) == {"accepted": 157, "no_target_level": 68,
                                            "time_or_position": 2}, "Unexpected decision totals")
    return rounds, history


def compare_index(path, candidates, exact):
    """Optionally audit membership and sensitivity to the time and space window."""
    with path.open("rb") as source:
        sha = hashlib.sha256()
        for chunk in iter(lambda: source.read(1 << 20), b""):
            sha.update(chunk)
    if exact:
        require(sha.hexdigest() == INDEX, "Index revision differs. Use --compare-index for a new index.")
    counts = defaultdict(set)
    found = {}
    with gzip.open(path, "rt", encoding="ascii") as source:
        for line in source:
            if "/profiles/D" not in line or ",A," not in line:
                continue
            name, stamp, y, x, ocean, *_ = line.split(",")
            if ocean != "A" or not (x and y and "2005" <= stamp[:4] <= "2024"):
                continue
            lon, lat = float(x), float(y)
            if not (-70 <= lon < -50 and 20 <= lat < 30):
                continue
            match = PATTERN.fullmatch(name)
            if not match:
                continue
            date = datetime.strptime(stamp, "%Y%m%d%H%M%S")
            for i, (west, south, width, height) in enumerate(BOXES):
                if west <= lon < west + width and south <= lat < south + height:
                    cell = int(lon >= west + width / 2) + 2 * int(lat >= south + height / 2)
                    counts[i, date.year, date.month, cell].add(match[1])
                    if i == len(BOXES) - 1 and date.month == 1:
                        require(name not in found, "Duplicate index entry")
                        delta = abs((date - datetime(date.year, 1, 16, 12)).total_seconds())
                        found[name] = date.year, cell, int(delta)
    if exact:
        require(found == candidates, "Source index does not reproduce the ranking keys")
    def covered(box, month, n):
        return sum(all(len(counts[box, y, month, c]) >= n for c in range(4)) for y in YEARS)
    coverage = [dict(box=box, at_least_one=[covered(i, m, 1) for m in range(1, 13)],
                     at_least_two=[covered(i, m, 2) for m in range(1, 13)])
                for i, box in enumerate(BOXES)]
    common = found.keys() & candidates.keys()
    return dict(sha256=sha.hexdigest(), same_archive=sha.hexdigest() == INDEX, rows=len(found),
                absent=len(candidates.keys() - common), added=len(found.keys() - common),
                changed=sum(found[k] != candidates[k] for k in common), coverage=coverage)
