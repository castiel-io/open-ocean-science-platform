"""Verify channel events, reflected paths and optional first turns in observed columns."""
import argparse
import json
from pathlib import Path
import sys
import tempfile

from column_rays import branches, channels
from january_profiles import compile_reference, standards
from mirror_check import run_mirrors
from verify_casts import ROOT, reference, sources
from verify_regional import stage
from verify_science import PINS, require


def program(name, backend="js"):
    base = ROOT / "_build" / backend / "release/build/cmd" / name / name
    if backend == "js":
        args = ["node", base.with_suffix(".js")]
    elif backend == "wasm-gc":
        args = ["moonrun", base.with_suffix(".wasm")]
    else:
        args = [base.with_suffix(".exe") if sys.platform == "win32" else base]
    require(args[-1].is_file(), f"First run moon build cmd/{name} --target {backend} --release --frozen")
    return args


def observed(cache, download):
    stage(cache, PINS, download)
    pins = sources()["nine"]
    paths = [cache / Path(key).name for key in pins]
    with tempfile.TemporaryDirectory(dir=cache) as directory:
        exe = compile_reference(cache, Path(directory))
        standards(exe)
        columns = {key: [(r["i"], r["z"], r["c"]) for r in layers]
                   for key, _, _, _, layers, _, _ in reference(cache, pins, exe) if len(layers) >= 2}
    return branches(program("argo"), cache, paths, columns)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--all-targets", action="store_true", help="Include native and Wasm GC for multipath")
    parser.add_argument("--cache", type=Path, help="Include observed rays from nine Argo files and GSW-C")
    parser.add_argument("--download", action="store_true", help="Fetch missing inputs in --cache")
    args = parser.parse_args()
    if args.download and not args.cache:
        parser.error("--download needs --cache")
    results = {"channel": channels(ROOT, program("bottom"))}
    if args.cache:
        results["observed"] = observed(args.cache.resolve(), args.download)
    targets = ["js", "wasm-gc", "native"] if args.all_targets else ["js"]
    results["mirrors"] = {t: run_mirrors(program("multipath", t)) for t in targets}
    print(json.dumps(results, indent=2, allow_nan=False))


if __name__ == "__main__":
    main()
