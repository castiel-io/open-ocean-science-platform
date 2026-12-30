"""Replay Tethys water properties and ENSO classifications from public inputs."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import csv
import hashlib
import json
import math
from pathlib import Path
import re
import shutil
import struct
import subprocess
import sys
import tempfile
from urllib.request import urlopen

ROOT = Path(__file__).resolve().parents[1]
GSW = "https://raw.githubusercontent.com/TEOS-10/GSW-C/585a98bc5721cbf17675b4495438c784ba4f8e87/"
GDAC = ("https://data-argo.ifremer.fr/dac/", "https://nrlgodae1.nrlmry.navy.mil/pub/outgoing/argo/dac/")
PINS = {
    "incois/2900782/profiles/D2900782_010.nc": "0c6d50047fb6a0e2e2f5a2449ad107a6299c98e42f607c07574e3500bb6c0c19",
    "aoml/5900400/profiles/D5900400_001.nc": "b4b7e844aed71c7d3013cb723eb7196c21f1aed899fe1b5c98c3ef75e66e8fb6",
    "aoml/5900400/profiles/D5900400_010.nc": "a3afb3f4dff0014c1abb00ecfdea15711ad0bead593b3c462a02b883c8a9f326",
    "aoml/5900400/profiles/D5900400_020.nc": "a5c0510c2c9d6fd7e743272b3f3a9d804c23cc843801a8a62c182558ba1ce1df",
    "aoml/5904468/profiles/D5904468_001.nc": "1983e53744c9f855cc24bf8b0fd883f5f55e2ebdcec74b09e61085a876a4874c",
    "aoml/5904676/profiles/D5904676_001.nc": "61c3f85482f67288be1b80b3751ea10b6752f89c85ad1d3c14b2c68a54085dd3",
    "coriolis/6902746/profiles/D6902746_001.nc": "68d69b6a2d8f8b695dbceffaf25dcbbb40d5848c7e8a37f41cb4094613bc4b82",
    "coriolis/6902746/profiles/D6902746_010.nc": "b331b1254831146682ee0f9124a7a8212badff16f1e440faf6f6ba3076970189",
    "coriolis/6904086/profiles/D6904086_001.nc": "4bbee0c510dbe053d04ef904edc47dfaf3a0f76e7e9c9b7d5b44cea5e5fcc058",
    "gsw_check_data.h": "32d2afb4b77ba300f09d35d7506aa56f84d6a6ac9be66bb65e8fa99f2d401db1",
    "gsw_internal_const.h": "6c0ceff0c3a85fa6f4036793eb325ea61942fb58c802263cf3265755b79b56c5",
    "gsw_oceanographic_toolbox.c": "02d475108d5e3746f960277c02d55664657323b4586a1a55a37fd745228b70b1",
    "gsw_saar.c": "c1cb7b5adff7f1f0cff12a8906161dd66c2b58be7831864af188db9ba461df92",
    "gsw_saar_data.h": "c70ee3416788371ffd6471bddf490e0c9173e823ce0a7b0a0880abfa21656b29",
    "gswteos-10.h": "b1814976e83d243fea57322281c439510e342401cb5d82ed265c264a922b5916",
    "LICENSE": "c367eb070d051bda7864004f51b568bd5a8b2168b4eba3002f50ad54c3d40f8e",
}
FIELDS = ("sa_g_kg", "ct_c", "rho_kg_m3", "speed_m_s", "depth_m")
REFERENCE = ("sa_from_sp", "ct_from_t", "rho", "sound_speed", "z_from_p")


def require(condition, message):
    if not condition:
        raise ValueError(message)


def run(command, *args):
    return subprocess.check_output(
        ["moon", "run", "cmd/" + command, "--target", "js", "--release", "--frozen", "--", *args],
        cwd=ROOT, encoding="utf-8")


def enso():
    path = ROOT / "docs/enso-20261224.csv"
    with path.open(encoding="ascii", newline="") as source:
        years = list(csv.DictReader(source))
    require(len(years) == 77, "Expected 1950 through 2026")
    labels = {"C": "cold", "W": "warm", "U": "unmarked"}
    phases = []
    for index in ("oni", "roni"):
        samples, expected = [], []
        for year, row in enumerate(years, 1950):
            values = row[index + "_tenths_c"].split()
            marks = row[index + "_labels"]
            require(int(row["year"]) == year and len(values) == len(marks) == (10 if year == 2026 else 12),
                    f"{index} incomplete or misplaced year {year}")
            samples.extend(int(v) for v in values)
            expected.extend(labels[c] for c in marks)
        text = ",".join(f"{v / 10:.1f}" for v in samples)
        rows = list(csv.DictReader(run("enso", "--values=" + text).splitlines()))
        require(len(rows) == 922, f"{index} expected 922 seasons")
        for i, row in enumerate(rows):
            require(int(row["season"]) == i + 1 and float(row["anomaly_C"]) == samples[i] / 10
                    and row["label"] == expected[i],
                    f'{index} {1950+i//12}-{i%12+1:02d}: expected {expected[i]}, got {row}')
        phases.append([row["label"] for row in rows])
    different = sum(a != b for a, b in zip(*phases, strict=True))
    require(different == 157, f"Unexpected ONI/RONI difference count: {different}")
    print(f"NOAA ONI + RONI: 1844/1844 labels match, {different} seasons differ between indices")


def fetch(key, digest):
    for base in GDAC if key.endswith(".nc") else (GSW, GSW):
        try:
            if shutil.which("curl"):
                data = subprocess.check_output([
                    "curl", "-q", "-fsSL", "--proto", "=https", "--connect-timeout", "10",
                    "--max-time", "45", "--max-filesize", "10485760", base + key])
            else:
                with urlopen(base + key, timeout=45) as response:
                    data = response.read(10 * 1024 * 1024)
            require(hashlib.sha256(data).hexdigest() == digest, "SHA-256 mismatch")
            return data
        except (OSError, ValueError, subprocess.CalledProcessError) as error:
            print(f"{base}{key}: {error}", file=sys.stderr)
    raise ValueError(f"Cannot obtain pinned input {key}. See docs/validation.md for offline replay.")


def prepare(cache, download, work):
    def stage(key):
        digest = PINS[key]
        path = cache / Path(key).name
        if not path.exists() and download:
            print(f"Fetching {key}", flush=True)
            data = fetch(key, digest)
            with path.open("xb") as output:
                output.write(data)
        require(path.is_file(), f"Missing {path}. Use --download once.")
        data = path.read_bytes()
        require(hashlib.sha256(data).hexdigest() == digest, f"Unexpected revision: {path}")
        # Compile in an isolated directory with only verified headers and sources.
        (work / path.name).write_bytes(data)

    with ThreadPoolExecutor(max_workers=4) as pool:
        list(pool.map(stage, PINS))


def compare(name, actual, expected, limits):
    maxima = [0.0] * len(FIELDS)
    for i, (row, ref) in enumerate(zip(actual, expected, strict=True)):
        for j, (a, b, limit) in enumerate(zip(row, ref, limits, strict=True)):
            error = abs(a - b)
            require(math.isfinite(error) and error <= limit,
                    f"{name} row {i}, {FIELDS[j]}: {a} vs {b} (limit {limit})")
            maxima[j] = max(maxima[j], error)
    print(f"{name}: {len(actual)} rows, max absolute errors", dict(zip(FIELDS, maxima)))


def standards(work):
    text = (work / "gsw_check_data.h").read_text(encoding="utf-8")

    def column(name):
        block = re.search(r"\b" + name + r"\[\d+\]\s*=\s*\{([^}]+)", text)[1]
        return [float(x) for x in block.strip().rstrip(",").split(",")]

    limits = [float(re.search(r"#define\s+" + key + r"_ca\s+(\S+)", text)[1]) for key in REFERENCE]
    lon, lat = column("long_cast"), column("lat_cast")
    inputs, expected = [], []
    columns = [column(k) for k in ("sp", "t", "p", *REFERENCE)]
    for i, values in enumerate(zip(*columns, strict=True)):
        if any(abs(x) > 1e10 for x in values):
            continue  # Missing slots in the three 45-level reference casts.
        sp, t, p, sa, ct, rho, speed, z = values
        inputs.append([sp, t, p, lon[i // 45], lat[i // 45]])
        expected.append([sa, ct, rho, speed, -z])
    require(len(inputs) == 98, "Expected 98 valid reference points")
    points = work / "points.json"
    points.write_text(json.dumps(inputs), encoding="ascii")
    compare("GSW check data", json.loads(run("watercheck", work, points)), expected, limits)
    return limits


def argo(work, limits):
    rows, properties, profiles = [], [], {}
    files = sorted(work.glob("*.nc"))
    for line in run("argo", "--levels", "--atlas", work, *files).splitlines():
        record = json.loads(line)
        key = (int(record["wmo"]), record["cycle"], record["profile"])
        if record["kind"] == "profile":
            require(key not in profiles, f"Duplicate profile {key}")
            profiles[key] = record
        elif record["kind"] == "level":
            profile = profiles[key]
            rows.append((*key, record["level"], record["sp"], record["t90_c"], record["p_dbar"],
                         profile["lon"], profile["lat"]))
            properties.append([record[field] for field in FIELDS])
        else:
            require(record["kind"] == "rejected", f"Unexpected record {line}")
    require(len(profiles) == 14 and len(rows) == 1734, "Argo profile or level count changed")
    digest = hashlib.sha256()
    for row in sorted(rows):
        digest.update(struct.pack(">4I5d", *row))
    require(digest.hexdigest() == "938b8e76b33919425faa915696910fe7a682c45ff78de05091a9ec2ed1d66628",
            "Argo sample identities, measurements or coordinates changed")

    shutil.copyfile(ROOT / "scripts/gsw_reference.c", work / "reference.c")
    sources = ["reference.c", "gsw_oceanographic_toolbox.c", "gsw_saar.c"]
    exe = work / ("reference.exe" if sys.platform == "win32" else "reference")
    if sys.platform == "win32":
        command = ["cl", "/nologo", "/O2", "/fp:precise", "/TP", "/EHsc", "/D_CRT_SECURE_NO_WARNINGS",
                   *sources, "/Fe:reference.exe"]
    else:
        command = ["cc", "-O2", "-ffp-contract=off", *sources, "-lm", "-o", "reference"]
    require(shutil.which(command[0]), f"Missing {command[0]} on PATH. See docs/validation.md.")
    subprocess.run(command, cwd=work, check=True)
    samples = "".join(" ".join(map(str, row[4:])) + "\n" for row in rows)
    result = subprocess.check_output([exe], cwd=work, input=samples, encoding="ascii")
    expected = [list(map(float, line.split())) for line in result.splitlines()]
    compare("Argo vs GSW-C", properties, expected, limits)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, default=ROOT / "_build/science", help="Directory of pinned inputs")
    parser.add_argument("--download", action="store_true", help="Fetch missing inputs, including GSW-C source")
    parser.add_argument("--enso-only", action="store_true", help="Run just the offline NOAA comparison")
    options = parser.parse_args()
    enso()
    if not options.enso_only:
        options.cache.mkdir(exist_ok=True, parents=True)
        with tempfile.TemporaryDirectory(dir=options.cache.resolve()) as directory:
            work = Path(directory)
            prepare(options.cache, options.download, work)
            argo(work, standards(work))


if __name__ == "__main__":
    main()
