"""Compare the public JS commands with independently decoded, pinned Argo profiles."""

import argparse
from collections import Counter, defaultdict
from concurrent.futures import ThreadPoolExecutor
import csv
import hashlib
from itertools import combinations
import json
import math
from pathlib import Path
import re
import shutil
import struct
import subprocess
import sys
from tempfile import TemporaryDirectory
from urllib.request import urlopen
import zlib

from bgc_chem import nitrate_result, ph_result
from bgc_io import Cast, Classic, check
from bgc_light import light_result, optical_profile
from bgc_profiles import FILL, compare_cycles, oxygen_profile, oxygen_result
from verify_science import GSW, PINS

ROOT = Path.cwd()
HERE = Path(__file__).resolve().parent
GDAC = "https://data-argo.ifremer.fr/dac/"
GROUPS = ("oxygen", "cycles", "chla", "par", "nitrate", "ph")
MAX_SIZE = 16 * 1024 * 1024
GSW_FILES = ("gsw_saar.c", "gsw_oceanographic_toolbox.c", "gswteos-10.h",
             "gsw_internal_const.h", "gsw_saar_data.h", "LICENSE")
CASES = {
    "oxygen": [(60, 2), (60, 1), (60, 6), (20, 2)],
    "chla": [(60, 2), (5, 2), (60, 5), (60, 4.2)],
    "cycles": [(60, 2), (20, 2), (5, 2), (60, 1)],
    "par": [(10, 5), (5, 5), (20, 5), (10, 1)],
    "nitrate": [(60, 2)],
}


def manifest(groups):
    cases = defaultdict(list)
    pins = {}
    ph = {}

    def add(row, dac, memberships):
        name, digest = row["file"], row["sha256"]
        match = re.fullmatch(r"(SD|BD|D)(\d{7})_\d{3}\.nc", name, re.ASCII)
        check(match and dac in {"aoml", "coriolis", "jma"} and re.fullmatch("[0-9a-f]{64}", digest)
              and name not in pins, "Bad input ID or duplicated pin")
        pins[name] = (GDAC + f"{dac}/{match[2]}/profiles/{name}", digest)
        for group in memberships:
            check(group in GROUPS, "Bad group")
            cases[group].append(name)

    with (HERE.parent / "docs/argo-bgc.csv").open(encoding="ascii", newline="") as source:
        for row in csv.DictReader(source):
            add(row, row["dac"], row["groups"].split())
    with (ROOT / "docs/argo-ph.csv").open(encoding="ascii", newline="") as source:
        for row in csv.DictReader(source):
            add(row, "aoml", ["ph"])
            ph[row["file"]] = row
    check(len(pins) == 75 and all(len(set(cases[k])) == len(cases[k]) == n
                                  for k, n in zip(GROUPS, (11, 4, 8, 8, 4, 42), strict=True)),
          "Incomplete case manifest")
    cases["nitrate"].extend(["BD1902489_001.nc", "BD5904655_001.nc"])
    wanted = {name for key in groups for name in cases[key]}
    requests = {name: pins[name] for name in sorted(wanted)}
    if groups != ("ph",):
        requests.update({k: (GSW + k, PINS[k]) for k in GSW_FILES})
    return cases, ph, requests


def stage(cache, requests, download):
    """No implicit network requests, no replacement of existing files."""
    missing = [name for name in requests if not (cache / name).is_file()]
    if missing and not download:
        raise ValueError(f"Missing {len(missing)} input(s), first {missing[0]}. "
                         "Supply the pinned files or use --download.")
    if download:
        cache.mkdir(parents=True, exist_ok=True)

    def prepare(name):
        path = cache / name
        url, digest = requests[name]
        if not path.exists() and download:
            try:
                with urlopen(url, timeout=45) as response:
                    check(response.url.startswith("https://"), "Non-HTTPS redirect")
                    blob = response.read(MAX_SIZE + 1)
            except OSError as exc:
                raise ValueError(f"Could not retrieve {name} from its public source") from exc
            check(len(blob) <= MAX_SIZE and hashlib.sha256(blob).hexdigest() == digest,
                  f"Upstream revision unavailable or changed for {name}")
            with path.open("xb") as out:
                out.write(blob)
        check(path.is_file() and path.stat().st_size <= MAX_SIZE and
              hashlib.sha256(path.read_bytes()).hexdigest() == digest,
              f"Local file does not match pin for {name}")

    with ThreadPoolExecutor(max_workers=2) as pool:
        list(pool.map(prepare, requests))


def build_reference(cache, work):
    for name in GSW_FILES:
        data = (cache / name).read_bytes()
        check(hashlib.sha256(data).hexdigest() == PINS[name], "GSW-C source changed")
        (work / name).write_bytes(data)
    shutil.copyfile(HERE / "bgc_reference.c", work / "bgc_reference.c")
    sources = ["bgc_reference.c", "gsw_oceanographic_toolbox.c", "gsw_saar.c"]
    if sys.platform == "win32":
        cmd = ["cl", "/nologo", "/O2", "/fp:precise", "/TP", "/EHsc", "/D_CRT_SECURE_NO_WARNINGS",
               *sources, "/Fe:bgc_reference.exe"]
        exe = work / "bgc_reference.exe"
    else:
        cmd = ["cc", "-O2", "-ffp-contract=off", *sources, "-lm", "-o", "bgc_reference"]
        exe = work / "bgc_reference"
    check(shutil.which(cmd[0]), f"Missing {cmd[0]} compiler. See docs/validation.md.")
    proc = subprocess.run(cmd, cwd=work, capture_output=True, timeout=180)
    check(proc.returncode == 0 and exe.is_file(), "Cannot build GSW-C. Check compiler and SDK paths.")
    return exe


def command(name):
    return ROOT / f"_build/js/release/build/cmd/{name}/{name}.js"


def node(script, *args, reject=False):
    proc = subprocess.run(["node", script, *args], cwd=ROOT, capture_output=True, timeout=60)
    if reject:
        check(proc.returncode == 2 and reject.encode() in proc.stderr.lower(),
              f"{script.stem} did not reject the deliberate {reject} error as expected")
        return None
    check(proc.returncode == 0, f"{script.stem} failed (exit {proc.returncode})")
    return proc.stdout


def cli(name, *args):
    return json.loads(node(command(name), *args))


def projected(cast, source, work, par=False):
    if source.read_bytes()[:3] == b"CDF":
        return source
    target = work / (source.stem + ("-par.cdf" if par else ".cdf"))
    mode = ["--par"] if par else []
    node(ROOT / "browser/platform/argo-classic.mjs", *mode, source, target)
    decoded = Classic(target.read_bytes())
    required = {"PLATFORM_NUMBER", "CYCLE_NUMBER", "DIRECTION", "PARAMETER_DATA_MODE",
                "STATION_PARAMETERS", "LATITUDE", "LONGITUDE", "JULD", "JULD_QC", "POSITION_QC"}
    channels = ("CHLA", "DOWNWELLING_PAR" if par else "DOXY")
    hydro = ("PRES",) if par else ("PRES", "TEMP", "PSAL")
    for key in channels + hydro:
        required.update(key + s for s in ("_ADJUSTED", "_ADJUSTED_QC", "_ADJUSTED_ERROR"))
    for key in channels:
        required.update((key, key + "_QC", key + "_dPRES"))
    check(required <= decoded.headers.keys(), "Incomplete Argo projection")
    # Require exact shapes, values and flags for every field the converter emits.
    for key in decoded.headers:
        check(decoded.read(key) == cast.field(key), f"Projection changed {key}")
    return target


class Comparison:
    """Subset comparison: require every expected key, all array rows and all nulls."""

    def __init__(self):
        self.worst = Counter()

    def compare(self, expected, actual, label="result", field=""):
        if isinstance(expected, dict):
            check(isinstance(actual, dict), f"{label} is not an object")
            for key, value in expected.items():
                check(key in actual, f"{label} missing {key}")
                self.compare(value, actual[key], f"{label}.{key}", key)
        elif isinstance(expected, list):
            check(isinstance(actual, list) and len(actual) == len(expected), f"{label} length")
            for j, (x, y) in enumerate(zip(expected, actual, strict=True)):
                self.compare(x, y, f"{label}[{j}]", field)
        elif type(expected) is float:
            check(type(actual) in (float, int) and math.isfinite(actual) and math.isfinite(expected),
                  f"{label} is not a finite number")
            # Pure input fields have exact binary values. Depth and integrals include
            # two implementations of pressure-to-depth conversion. Units follow each key.
            if field in {"lat", "lon", "juld", "p_dbar", "t90_c", "sp", "oxygen_umol_kg",
                         "oxygen_error_umol_kg", "mg_m3", "error_mg_m3", "samples", "values"}:
                limit = 0.0
            elif field == "max_abs_residual":
                limit = 1e-14
            elif field.endswith("_m") or field in {"par", "chla", "integral_mg_m2", "distance_km"}:
                limit = 2e-8
            else:
                limit = 2e-10
            error = abs(expected - actual)
            check(error <= limit, f"{label} absolute error {error:.4g} exceeds {limit:g}")
            self.worst[field] = max(error, self.worst[field])
        else:
            check(type(expected) is type(actual) and expected == actual, f"{label} mismatch")

    def maxima(self, *fields):
        return {key: float(f"{self.worst[key]:.5g}") for key in fields if key in self.worst}


class Replay:
    def __init__(self, cache, work, exe):
        self.cache = cache
        self.work = work
        self.exe = exe
        self.profiles = {}

    def oxygen(self, name):
        if name not in self.profiles:
            src = self.cache / name
            cast = Cast(src)
            profile = oxygen_profile(cast, self.exe)
            self.profiles[name] = (profile, projected(cast, src, self.work))
        return self.profiles[name]

    def bgc(self, first, gap, threshold, other=None):
        args = ["--levels", "--atlas", self.work, f"--gap={gap}", f"--threshold={threshold}"]
        if other is not None:
            args += ["--compare", other]
        return cli("bgc", *args, first)

    def profiles_check(self, names, group):
        audit, counts = Comparison(), Counter()
        for name in names:
            profile, source = self.oxygen(name)
            counts["accepted_oxygen"] += profile["accepted"]
            counts["empty_oxygen_profiles"] += not profile["accepted"]
            if group == "chla":
                pairs = profile["chlorophyll"]["accepted"]
                counts["pairs"] += pairs
                counts["paired_profiles"] += pairs > 0
            for gap, threshold in CASES[group]:
                expected = oxygen_result(profile, gap, threshold)
                audit.compare(expected, self.bgc(source, gap, threshold), name)
                counts["runs"] += 1
                if gap == 20:
                    counts["singletons_20m"] += sum(s["count"] == 1 for s in expected["coverage"])
        if group == "oxygen":
            check((counts["accepted_oxygen"], counts["empty_oxygen_profiles"], counts["singletons_20m"])
                  == (1814, 2, 189), "Reference oxygen denominators changed")
            node(command("bgc"), "--atlas", self.work, "--gap=0", source, reject="gap")
        else:
            check((counts["pairs"], counts["paired_profiles"]) == (690, 5),
                  "Reference chlorophyll denominators changed")
        return dict(counts, files=len(names), max_abs=audit.maxima(
            "oxygen_mg_l", "depth_m", "ct_c", "sigma0_kg_m3", "thickness_m", "integral_mg_m2"))

    def cycles(self, names):
        audit, counts = Comparison(), Counter()
        ordered = sorted((self.oxygen(name) for name in names), key=lambda item: item[0]["cycle"])
        for (a, ap), (b, bp) in combinations(ordered, 2):
            for gap, threshold in CASES["cycles"]:
                comparison = compare_cycles(a, b, gap, threshold)
                expected = dict(kind="argo_oxygen_cycles", earlier=oxygen_result(a, gap, threshold),
                                later=oxygen_result(b, gap, threshold), comparison=comparison)
                # Give the command both chronological and reverse order across the grid.
                first, other = (bp, ap) if counts["runs"] % 2 else (ap, bp)
                audit.compare(expected, self.bgc(first, gap, threshold, other),
                              f"cycles[{a['cycle']},{b['cycle']},{gap},{threshold}]")
                counts["runs"] += 1
                counts["spans"] += len(comparison["spans"])
                counts["aligned"] += sum(len(s["rows"]) for s in comparison["spans"])
        check(counts["aligned"] == 7721, "Reference alignment denominator changed")
        sample = ordered[0][1]
        node(command("bgc"), "--atlas", self.work, "--compare", sample, sample, reject="cycle")
        return dict(counts, files=len(names), max_abs=audit.maxima(
            "mean_delta_mg_l", "common_m", "delta_ct_c", "delta_sigma0_kg_m3", "delta_mg_l"))

    def par(self, names):
        audit, status = Comparison(), Counter()
        totals = Counter()
        for name in names:
            src = self.cache / name
            cast = Cast(src)
            profile = optical_profile(cast, self.exe)
            projected_file = projected(cast, src, self.work, par=True)
            for key in ("par", "chla"):
                totals[key] += len(profile[0][key]["samples"])
            for fit, gap in CASES["par"]:
                expected = light_result(profile, fit, gap)
                actual = cli("par", projected_file, "--fit", str(fit), "--gap", str(gap))
                audit.compare(expected, actual, f"{name}[fit={fit},gap={gap}]")
                status[expected["analysis"]["status"]] += 1
        check(status == {"ok": 15, "scatter": 4, "coverage": 1, "deep_start": 4, "gap": 8},
              "Reference optical outcomes changed")
        node(command("par"), projected_file, "--fit", "21", reject="fit")
        return dict(files=len(names), runs=sum(status.values()), samples=totals, status=status,
                    max_abs=audit.maxima("one_percent_m", "upper_kd", "peak_percent", "surface"))

    def nitrate(self, names):
        audit = Comparison()
        cases = {}
        for name in names:
            if not name.startswith("SD"):
                continue
            profile, source = self.oxygen(name)
            audit.compare(oxygen_result(profile, 60, 2), self.bgc(source, 60, 2), name)
            sd = Cast(self.cache / name)
            core_path, bio_path = self.cache / name[1:], self.cache / ("B" + name[1:])
            core, bio = Cast(core_path), Cast(bio_path)
            for path, cast, keys in [(core_path, core, ("PRES", "PRES_ADJUSTED")),
                                     (bio_path, bio, ("PRES", "DOXY_ADJUSTED", "NITRATE_ADJUSTED"))]:
                for key in keys:
                    values = [None if x == FILL else x for x in cast.field(key)[1]]
                    expected = dict(name=key, axes=["N_PROF", "N_LEVELS"],
                                    shape=[cast.nprof, cast.nlevels], values=values,
                                    missing=values.count(None))
                    audit.compare(expected, cli("cf", path, "--variable=" + key), key)
            result = nitrate_result(sd, core, bio, profile)
            label = "observed" if sd.wmo == "5904655" else "unsampled"
            check(label not in cases, "Duplicate nitrate case")
            cases[label] = result
        check(cases["observed"] == dict(accepted=62, both_qc1=62, shifted_nitrate=0, shifted_oxygen=0,
                                        same_pressure=62, negative=14, at_minimum=True,
                                        nitrate_umol_kg=40.314), "Positive nitrate case changed")
        check(cases["unsampled"] == dict(accepted=502, both_qc1=77, shifted_nitrate=50, shifted_oxygen=7,
                                         same_pressure=20, negative=0, at_minimum=False,
                                         nitrate_umol_kg=None), "Negative nitrate case changed")
        return cases


def ph_check(cache, rows):
    audit = Comparison()
    by_float, counts = Counter(), Counter()
    peak = 0.0
    for name, row in rows.items():
        expected = ph_result(Cast(cache / name))
        actual = cli("phcheck", cache / name)
        audit.compare(expected, actual, name)
        check(("max_abs_residual" in actual) == bool(expected["oxygen_pairs"]),
              "Unexpected residual when no error pairs exist")
        audit.compare(dict(status=row["status"], oxygen_pairs=int(row["pairs"]),
                           ph_qc1=int(row["qc1"]), missing_oxygen=int(row["missing"]),
                           nitrate_pairs=int(row["nitrate_pairs"]), nitrate_identical=int(row["identical"])),
                      expected, "public manifest vs independent reading")
        by_float[expected["wmo"]] += expected["oxygen_pairs"]
        for key in ("oxygen_pairs", "missing_oxygen", "formula_matches", "nitrate_pairs",
                    "nitrate_identical", "ph_qc1"):
            counts[key] += expected[key]
        counts[expected["status"]] += 1
        peak = max(expected.get("max_abs_residual", 0), peak)
    clusters = sorted(by_float.values(), reverse=True)
    check(clusters == [17651, 510, 509, 509, 509, 62, 0, 0] and counts["missing_oxygen"] == 40,
          "Per-float pH denominators changed")
    return dict(counts, files=len(rows), pairs_by_float=clusters, excluding_largest=sum(clusters[1:]),
                max_abs_residual=peak)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, default=ROOT / "_build/science")
    parser.add_argument("--only", choices=GROUPS, help="Run one independent group")
    parser.add_argument("--download", action="store_true", help="Fetch missing pinned inputs")
    args = parser.parse_args()
    groups = (args.only,) if args.only else GROUPS
    check((ROOT / "scripts/verify_science.py").is_file(), "Run from the Tethys source root")
    cache = args.cache.resolve()
    cases, ph, requests = manifest(groups)
    stage(cache, requests, args.download)
    required = {"par" if k == "par" else "phcheck" if k == "ph" else "bgc" for k in groups}
    if "nitrate" in groups:
        required.add("cf")
    check(shutil.which("node"), "Node.js 24 is required")
    for name in sorted(required):
        check(command(name).is_file(), f"Build cmd/{name} for JS in release mode first")
    result = {}
    with TemporaryDirectory(dir=cache) as tmp:
        work = Path(tmp)
        exe = None if groups == ("ph",) else build_reference(cache, work)
        run = Replay(cache, work, exe)
        for group in groups:
            if group == "ph":
                result[group] = ph_check(cache, ph)
            elif group in ("oxygen", "chla"):
                result[group] = run.profiles_check(cases[group], group)
            else:
                result[group] = getattr(run, group)(cases[group])
    print(json.dumps(result, indent=2, sort_keys=True, allow_nan=False))


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, IndexError, TypeError, struct.error, zlib.error,
            subprocess.SubprocessError) as error:
        if isinstance(error, (OSError, subprocess.SubprocessError)):
            detail = "I/O or subprocess error. Check the cache, build and compiler."
        else:
            detail = str(error)
        print("BGC replay failed:", detail, file=sys.stderr)
        sys.exit(1)
