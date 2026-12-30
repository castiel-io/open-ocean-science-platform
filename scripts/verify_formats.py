"""Exercise the public CF/Argo commands and the workbench HDF/grid reader with small files."""
import argparse
from dataclasses import replace
import hashlib
import json
import math
from pathlib import Path
import shutil
import struct
import subprocess
import sys
from tempfile import TemporaryDirectory
from urllib.request import urlopen

from format_classic import Column, FORMAT, encode, packed, profile_columns, synthetic
from format_grid import grid
from verify_science import PINS, fetch, require

ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / "_build"
HDF_SOURCE = "https://raw.githubusercontent.com/HDFGroup/hdf5/hdf5_1.14.6/tools/test/h5dump/testfiles/"
HDF_PINS = {
    "tdset.h5": "4b15099e0c348680f8e4f59490e7d3eca7af3cc5ce02fc77cd374bed727215c6",
    "tfilters.h5": "11b5c8cfb525e8d8c16b5e4e869ec125dcaf3097571f4d9b69a69fcd088cfaba",
}
OBSERVATIONS = {"PRES_ADJUSTED": "Pa", "TEMP_ADJUSTED": "K", "PSAL_ADJUSTED": "",
                "LATITUDE": "", "CYCLE_NUMBER": ""}


def stage(args, key, digest):
    path = args.cache / Path(key).name
    if args.download and not path.exists():
        args.cache.mkdir(parents=True, exist_ok=True)
        if key.endswith(".nc"):
            data = fetch(key, digest)
        elif shutil.which("curl"):
            data = subprocess.check_output(["curl", "-q", "-fsSL", "--proto", "=https",
                                            "--max-time", "45", "--max-filesize", "1048576",
                                            HDF_SOURCE+key], timeout=55)
        else:
            with urlopen(HDF_SOURCE+key, timeout=45) as response:
                data = response.read(1048576)
        require(hashlib.sha256(data).hexdigest() == digest, "upstream change: " + path.name)
        with path.open("xb") as out:
            out.write(data)
    require(path.is_file() and path.stat().st_size <= 1048576, "missing or oversized " + path.name)
    data = path.read_bytes()
    require(hashlib.sha256(data).hexdigest() == digest, "wrong SHA-256: " + path.name)
    return data


def build(name):
    subprocess.run(["moon", "build", "cmd/"+name, "--target", "js", "--release", "--frozen"],
                   cwd=ROOT, check=True, stdout=subprocess.DEVNULL, timeout=120)


def run(file, variable="", unit="", *, argo=False, reject=False):
    name, opts = ("argo", ["--levels"]) if argo else ("cf", [])
    if variable:
        opts.append("--variable="+variable)
    if unit:
        opts.append("--units="+unit)
    script = BUILD / "js/release/build/cmd" / name / (name+".js")
    p = subprocess.run(["node", script, file, *opts], encoding="utf-8", capture_output=True,
                       cwd=ROOT, timeout=45)
    where = f"{file.name} {name} {opts}"
    if reject:
        require(p.returncode == 2 and (p.stderr or p.stdout).strip(), where+" must report invalid input")
        return
    require(p.returncode == 0, where+" "+(p.stderr or p.stdout)[:160])
    if argo:
        return [json.loads(line) for line in p.stdout.splitlines()]
    return json.loads(p.stdout)


def compare(file, dims, cols, checks, version):
    total = missing = 0
    peak = 0
    for name, unit, expected in checks:
        row, col = run(file, name, unit), cols[name]
        label = f"{file.name} {name}"
        source = col.attrs.get("units", (2, b""))[1].decode("ascii").strip()
        metadata = dict(kind="variable", name=name, format=f"CDF-{version}", axes=list(col.axes),
                        shape=[dims[x] for x in col.axes], source_units=source, units=unit or source,
                        missing=expected.count(None), scale_factor=-.5 if name == "temp" else 1,
                        add_offset=6 if name == "temp" else 0)
        for key, ref in metadata.items():
            require(row[key] == ref, f"{label} {key}: {row[key]} vs {ref}")
        for i, (actual, ref) in enumerate(zip(row["values"], expected, strict=True)):
            total += 1
            if ref is None:
                require(actual is None, f"{label} offset {i} must be missing")
                missing += 1
            else:
                require(type(actual) in (int, float) and abs(actual-ref) <= 1e-10,
                        f"{label} offset {i}: {actual} vs {ref}")
                peak = max(peak, abs(actual-ref))
    return total, missing, peak


def classic(work, args):
    build("cf")
    dims, cols, checks = synthetic()
    total = missing = 0
    peak = 0
    for version, record in [(1, None), (2, None), (1, "hour"), (2, "hour")]:
        file = work / f"matrix-{version}-{record}.nc"
        order = dict(reversed(list(cols.items()))) if version == 2 else cols
        file.write_bytes(encode(dims, order, version, record))
        signature = run(file)
        require(signature == dict(kind="signature", format=f"CDF-{version}", signature_offset=0,
                                  size_bytes=file.stat().st_size), file.name+" signature")
        n, m, err = compare(file, dims, cols, checks, version)
        total, missing, peak = total+n, missing+m, max(peak, err)
    # One odd-width byte record field uses three bytes per row, with no inter-row padding.
    single = {"q": Column(("hour", "x"), 1, packed(1, *range(-4, 5)))}
    only = work / "unpad.nc"
    only.write_bytes(encode({"hour": 3, "x": 3}, single, 2, "hour"))
    compare(only, {"hour": 3, "x": 3}, single, [("q", "", list(range(-4, 5)))], 2)
    for name, unit in [("", "K"), ("quality", "km"), ("label", ""), ("temp", "Pa")]:
        run(file, name, unit, reject=True)
    attrs = cols["temp"].attrs
    for change in [{"valid_range": (3, packed(3, -2, 5))}, {"add_offset": (6, packed(6, 6))}]:
        bad = work / "conflict.nc"
        bad.write_bytes(encode(dims, dict(cols, temp=replace(cols["temp"], attrs=attrs | change)), 1))
        run(bad, "temp", reject=True)
    return dict(layouts=4, matrix_values=total, masked=missing, max_abs=peak,
                unpadded_byte_values=9, rejected=6)


def measured(columns):
    """Read only the named pins' unscaled, fixed fields with Python's big-endian decoder."""
    checks = []
    for name, unit in OBSERVATIONS.items():
        col = columns[name]
        fmt = ">" + FORMAT[col.kind]
        require(not {"scale_factor", "add_offset", "missing_value", "valid_range"}.intersection(col.attrs),
                "the independent fixed-field reference needs unscaled observations")

        def attr(key, default):
            return struct.unpack(fmt, col.attrs[key][1])[0] if key in col.attrs else default

        fill = attr("_FillValue", None)
        low, high = attr("valid_min", -math.inf), attr("valid_max", math.inf)
        values = []
        for (x,) in struct.iter_unpack(fmt, col.raw):
            if x == fill or not math.isfinite(x) or not low <= x <= high:
                values.append(None)
            else:
                values.append(x*10000 if unit == "Pa" else x+273.15 if unit == "K" else x)
        checks.append((name, unit, values))
    return checks


def argo(work, args):
    if not args.cache:
        return {"status": "skipped", "reason": "no --cache or --download"}
    build("cf")
    build("argo")
    pins = {k: v for k, v in PINS.items() if k.endswith(".nc")}
    extra = json.loads((ROOT/"browser/platform/data/transects.json").read_bytes())
    pins.update({r["path"]: r["sha256"] for r in extra
                 if Path(r["path"]).name in ("D6904087_001.nc", "D5904679_001.nc")})
    require(len(pins) == 11, "incomplete profile list")
    files = {}
    maximum = 0
    for key, digest in sorted(pins.items()):
        src = stage(args, key, digest)
        dims, cols = profile_columns(src)
        checks = measured(cols)
        base = Path(key).name
        # Preserve each fixed field's bytes. Exclude history from the three projections.
        rev = dict(reversed(list(cols.items())))
        variants = [src, encode(dims, rev, 2), encode(dims, cols, 1, "N_PROF"),
                    encode(dims, rev, 2, "N_PROF")]
        for i, data in enumerate(variants):
            file = work / f"{i}-{base}"
            file.write_bytes(data)
            total, missing, err = compare(file, dims, cols, checks, [1, 2, 1, 2][i])
            maximum = max(maximum, err)
            rows = run(file, argo=True)
            if i == 0:
                first = rows
                require(sum(r["kind"] == "profile" for r in rows) == dims["N_PROF"], base+" profile count")
            else:
                require(rows == first, f"{file.name} changed the profile, QC or level output")
        files[base] = dict(profiles=dims["N_PROF"], levels_per_profile=dims["N_LEVELS"],
                           elements=total, missing=missing, sha256=digest)
    elements = sum(r["elements"] for r in files.values())
    missing = sum(r["missing"] for r in files.values())
    return dict(original_files=len(files), profiles=sum(r["profiles"] for r in files.values()),
                elements=elements, missing=missing, layouts_checked=4*len(files),
                element_comparisons=4*elements, missing_comparisons=4*missing, max_abs=maximum, files=files)


def worker(work, operation):
    output = subprocess.check_output(["node", ROOT / "scripts/format_hdf.mjs", work, operation],
                                     cwd=ROOT, encoding="utf-8", timeout=60)
    return json.loads(output)


def hdf(work, args):
    build("cf")
    for name in ("south", "reverse", "irregular", "duplicate", "gap", "empty"):
        (work / (name+".h5")).write_bytes(grid(name))
    if args.cache:
        for name, digest in HDF_PINS.items():
            (work / name).write_bytes(stage(args, name, digest))
    file = work / "south.h5"
    sig = run(file)
    require(sig["format"] == "HDF5" and sig["signature_offset"] == 0, "expected HDF5 signature")
    run(file, "temp", reject=True)  # Decoding this format belongs to the workbench.
    return worker(work, "hdf")


def compatibility(work, args):
    """Exploratory cross-reader probes kept separate from documented baseline checks."""
    build("cf")
    aliases = {"plural": ("degrees_Celsius", "degree_Celsius"), "singular": ("degree_Celsius", "degrees_Celsius"),
               "kelvin": ("K", "kelvin"), "degC": ("degC", "K")}
    if args.cache:
        (work / "tfilters.h5").write_bytes(stage(args, "tfilters.h5", HDF_PINS["tfilters.h5"]))
    classic_results = {}
    for key, (unit, target) in aliases.items():
        (work / (key+".h5")).write_bytes(grid(key, unit))
        base = 277 if unit == "K" else -2
        file = work / (key+".nc")
        data = Column(("x",), 3, packed(3, base, base+1), {"units": (2, unit.encode())})
        file.write_bytes(encode({"x": 2}, {"temp": data}, 1))
        require(run(file, "temp")["values"] == [base, base+1], "invalid control for "+key)
        try:
            row = run(file, "temp", target)
            expected = [271.15, 272.15] if target == "K" else [base, base+1]
            require(row["values"] == expected and row["units"] == target, "unexpected values or units")
            classic_results[key] = "pass"
        except ValueError as error:
            classic_results[key] = str(error)
    hdf_results = worker(work, "compat")
    passed = all(v == "pass" for v in [*classic_results.values(), *hdf_results.values()])
    return dict(status="pass" if passed else "fail", aliases=aliases, classic=classic_results, hdf=hdf_results,
                mixed_default_requested=bool(args.cache))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    groups = dict(classic=classic, argo=argo, hdf=hdf, compat=compatibility)
    parser.add_argument("case", choices=["standard", "all", *groups], nargs="?", default="standard")
    parser.add_argument("--cache", type=Path, help="also read the pinned public files from this directory")
    parser.add_argument("--download", action="store_true", help="obtain missing public files only")
    args = parser.parse_args()
    if args.case == "classic" and (args.cache or args.download):
        parser.error("classic uses only generated inputs")
    if args.download and not args.cache:
        args.cache = BUILD / "format-inputs"
    if args.case == "argo" and not args.cache:
        parser.error("argo requires --cache or --download")
    BUILD.mkdir(exist_ok=True)
    output = {}
    for key, check in groups.items():
        if args.case not in ("standard", "all", key) or (args.case == "standard" and key == "compat"):
            continue
        try:
            with TemporaryDirectory(dir=BUILD) as tmp:
                result = check(Path(tmp), args)
                result.setdefault("status", "pass")
                output[key] = result
        except (OSError, ValueError, ArithmeticError, LookupError, TypeError, struct.error,
                subprocess.SubprocessError) as error:
            output[key] = dict(status="fail", reason=str(error))
    print(json.dumps(output, indent=2, allow_nan=False))
    return int(any(row["status"] == "fail" for row in output.values()))


if __name__ == "__main__":
    sys.exit(main())
