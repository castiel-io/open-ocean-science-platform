"""Replay the January selection, WOA anomalies and both decades from a checkout."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
from pathlib import Path
import sys
from urllib.request import urlopen

from january_climate import NOAA, climatology, statistics
from january_selection import compare_index, inventory, select
from verify_science import PINS, fetch, require

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / "browser/platform/data"


def stage(cache, pins, download):
    """No implicit requests. Only content matching the exact pins can enter the cache."""
    if download:
        cache.mkdir(parents=True, exist_ok=True)
    missing = [key for key in pins if not (cache / Path(key).name).is_file()]
    if missing and not download:
        raise ValueError(f"Missing {len(missing)} inputs including {missing[0]}. Use --download.")

    def ensure(key):
        path = cache / Path(key).name
        if not path.exists() and download:
            if key in NOAA:
                with urlopen(NOAA[key][0], timeout=60) as source:
                    require(source.url.startswith("https://"), "Unexpected WOA redirect")
                    raw = source.read(10 * 1024 * 1024)
            else:
                raw = fetch(key, pins[key])
            require(hashlib.sha256(raw).hexdigest() == pins[key], f"Upstream revision changed: {key}")
            with path.open("xb") as out:
                out.write(raw)
        require(path.is_file() and path.stat().st_size < 10 * 1024 * 1024
                and hashlib.sha256(path.read_bytes()).hexdigest() == pins[key], f"Bad input: {key}")
    with ThreadPoolExecutor(max_workers=2) as pool:
        list(pool.map(ensure, pins))


def load(path, expected):
    raw = path.read_bytes().replace(b"\r\n", b"\n")
    require(hashlib.sha256(raw).hexdigest() == expected, f"Stale input: {path.name}")
    return json.loads(raw)


def replay(args):
    candidates, pins, decisions, rounds = inventory(ROOT / "docs/argo-january.csv")
    report = {"candidates": len(candidates), "tried": len(pins)}
    if args.index or args.compare_index:
        report["index"] = compare_index(args.index or args.compare_index, candidates, bool(args.index))
    archive = json.loads((DATA / "regional-check.json").read_bytes())
    sample = load(DATA / "regional.json", archive["sample"])
    grid = load(DATA / "woa-january.json", archive["grid"])
    rebuilt = None
    if args.cache:
        from january_profiles import independently_rebuild
        requests = {k: h for k, h in PINS.items() if "/" not in k}
        requests.update(pins)
        requests.update({k: h for k, (_, h) in NOAA.items()})
        stage(args.cache, requests, args.download)
        report["climatology"] = climatology(args.cache, grid)
        source, rebuilt, report["profiles"] = independently_rebuild(args.cache, pins, sample["pressures"])
        require(source == decisions, "Observed eligibility does not reproduce the manifest")
        decisions = source
    report["eligibility"] = "independent source QC" if rebuilt else "recorded decisions"
    actual, report["attempted_and_retained"] = select(candidates, decisions, sample["coverage"])
    require(actual == rounds, "Selection rounds changed")
    expected = {k: pins[k] for k in actual if decisions[k] == "accepted"}
    require(len(sample["casts"]) == len(expected) == 157 and
            expected == {c["path"]: c["sha256"] for c in sample["casts"]}, "Wrong published sample")
    seen = set()
    for cast in sample["casts"]:
        year, cell, _ = candidates[cast["path"]]
        key = year, cast["wmo"]
        require(key not in seen and (year, cell) == (int(cast["date"][:4]), cast["cell"])
                and cast["path"].split("/")[1] == cast["wmo"], "Unexpected year, cell or repeated float")
        seen.add(key)
    report["statistics"] = statistics(sample, grid, archive, rebuilt)
    return report


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, help="Rebuild from pinned Argo, WOA23 and GSW-C inputs")
    parser.add_argument("--download", action="store_true", help="Fetch missing cache entries")
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--index", type=Path, help="Require the exact 2026-12-24 GDAC archive")
    group.add_argument("--compare-index", type=Path, help="Report differences for another GDAC .txt.gz")
    args = parser.parse_args()
    if args.download and not args.cache:
        parser.error("--download requires --cache")
    try:
        print(json.dumps(replay(args), allow_nan=False, indent=2))
    except (ValueError, OSError, KeyError, IndexError) as exc:
        sys.exit(f"January comparison failed: {exc}")
