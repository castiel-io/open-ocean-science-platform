"""Replay the published pH metadata comparison. Only --download uses the network."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import csv
import hashlib
import json
from pathlib import Path
import re
import ssl
import subprocess
from urllib.request import urlopen

ROOT = Path(__file__).resolve().parents[1]
CLI = ROOT / "_build/js/release/build/cmd/phcheck/phcheck.js"
LIMIT = 16 * 1024 * 1024


def verify(row, directory, context):
    name = row["file"]
    match = re.fullmatch(r"BD([0-9]{7})_([0-9]{3})\.nc", name)
    if not match:
        raise ValueError("Invalid manifest entry")
    wmo, cycle = match.groups()
    path = directory / name
    if context and not path.exists():
        url = f"https://data-argo.ifremer.fr/dac/aoml/{wmo}/profiles/{name}"
        with urlopen(url, timeout=45, context=context) as response:
            data = response.read(LIMIT + 1)
        if hashlib.sha256(data).hexdigest() != row["sha256"]:
            raise ValueError("GDAC checksum changed, snapshot unavailable")
        with path.open("xb") as output:
            output.write(data)
    if path.stat().st_size > LIMIT or hashlib.sha256(path.read_bytes()).hexdigest() != row["sha256"]:
        raise ValueError("Local file differs from snapshot")
    result = json.loads(subprocess.check_output(["node", CLI, path]))
    pairs = int(row["pairs"])
    missing = int(row["missing"])
    expected = dict(wmo=wmo, cycle=int(cycle), status=row["status"],
                    ph_error_count=pairs + missing, ph_qc1=int(row["qc1"]),
                    oxygen_pairs=pairs, missing_oxygen=missing, formula_matches=pairs,
                    nitrate_pairs=int(row["nitrate_pairs"]), nitrate_identical=int(row["identical"]))
    for key, value in expected.items():
        if result.get(key) != value:
            raise ValueError(f"{key}: expected {value}, got {result.get(key)}")
    residual = result.get("max_abs_residual")
    if pairs and (residual is None or not 0 <= residual < 1e-6):
        raise ValueError("Residual outside screening tolerance")
    return pairs, residual


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("--download", action="store_true", help="Fetch missing files from Argo GDAC")
    args = parser.parse_args()
    if not CLI.is_file():
        parser.error("Build cmd/phcheck for JS in release mode first")
    if args.download:
        args.directory.mkdir(parents=True, exist_ok=True)
    with (ROOT / "docs/argo-ph.csv").open(encoding="utf-8", newline="") as source:
        rows = list(csv.DictReader(source))
    if len(rows) != 42 or len({r["file"] for r in rows}) != 42:
        parser.error("Expected 42 distinct files")
    verified = total = 0
    worst = 0.0
    context = ssl.create_default_context() if args.download else None
    with ThreadPoolExecutor(max_workers=4) as pool:
        jobs = [pool.submit(verify, row, args.directory.resolve(), context) for row in rows]
        for row, job in zip(rows, jobs):
            try:
                count, residual = job.result()
            except (OSError, ValueError, subprocess.CalledProcessError) as exc:
                print(row["file"], exc)
                continue
            verified += 1
            total += count
            if count:
                worst = max(worst, residual)
    print(f"{verified}/{len(rows)} files verified, {total} pairs, max residual {worst:.3g}")
    if verified != len(rows):
        raise SystemExit(1)


if __name__ == "__main__":
    main()
