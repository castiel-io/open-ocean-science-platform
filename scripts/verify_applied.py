"""Independent checks of the public teaching commands. See verify_applied.md."""
import argparse
import hashlib
import json
import math
from pathlib import Path
import subprocess
import sys

from applied_chemistry import carbonate, oxygen
from applied_dynamics import coastal, currents, drift, offshore, waves
from applied_transects import estuary, optics

ROOT = Path(__file__).resolve().parents[1]
CASES = {fn.__name__: fn for fn in
         (waves, coastal, currents, drift, carbonate, oxygen, optics, estuary, offshore)}


class Replay:
    def __init__(self, name, args):
        self.name, self.args = name, args
        self.calls = self.rejected = 0
        self.errors, self.limits = {}, {}
        self.inputs = hashlib.sha256()
        self.script = ROOT / "_build/js/release/build/cmd" / name / (name + ".js")
        subprocess.run(["moon", "build", "cmd/" + name, "--target", "js", "--release", "--frozen"],
                       cwd=ROOT, stdout=subprocess.DEVNULL, check=True, timeout=120)

    def text(self, *options, reject=False):
        self.calls += 1
        self.inputs.update((json.dumps(options, separators=(",", ":")) + "\n").encode("utf-8"))
        p = subprocess.run(["node", self.script, *options], cwd=ROOT, encoding="utf-8",
                           capture_output=True, timeout=60)
        diagnostic = (p.stderr or p.stdout).strip() if reject else p.stdout.strip()
        if p.returncode != (2 if reject else 0) or not diagnostic:
            raise ValueError(f"{self.name} call {self.calls}, arguments {str(options)[:230]}, "
                             f"exit {p.returncode}, output {(p.stderr or p.stdout)[:180]}")
        if reject:
            self.rejected += 1
        return p.stdout.splitlines()

    def rows(self, *options):
        return [json.loads(line) for line in self.text(*options)]

    def one(self, *options):
        row, = self.rows(*options)
        return row

    def equal(self, key, value, expected):
        if value != expected or isinstance(value, bool) != isinstance(expected, bool):
            raise ValueError(f"{self.name} call {self.calls}, {key}: {value!r} != {expected!r}")

    def near(self, key, value, expected, tolerance):
        if type(value) not in (int, float):
            raise ValueError(f"{self.name} call {self.calls}, {key}: invalid {value!r}")
        error = abs(value - expected)
        if not math.isfinite(error) or error > tolerance:
            raise ValueError(f"{self.name} call {self.calls}, {key}: {value} vs {expected} "
                             f"(absolute tolerance {tolerance})")
        self.limits[key] = tolerance
        self.errors[key] = max(self.errors.get(key, 0), float(error))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("case", choices=["all", *CASES], default="all", nargs="?")
    parser.add_argument("--gsw-cache", type=Path, help="also check oxygen against pinned GSW-C")
    parser.add_argument("--modis-cache", type=Path, help="also read two ERDDAP CSV exports")
    parser.add_argument("--download", action="store_true", help="fetch missing GSW-C files only")
    args = parser.parse_args()
    if args.modis_cache and args.case not in ("all", "optics"):
        parser.error("use --modis-cache DIR with optics or all")
    if (args.download and not args.gsw_cache) or (args.gsw_cache and args.case not in ("all", "oxygen")):
        parser.error("use --download with --gsw-cache DIR and either oxygen or all")
    failed = False
    report = {}
    for name, test in CASES.items():
        if args.case not in ("all", name):
            continue
        try:
            runner = Replay(name, args)
            summary = test(runner)
            report[name] = dict(status="pass", calls=runner.calls, rejected=runner.rejected,
                                summary=summary, max_abs=runner.errors, tolerance=runner.limits,
                                argv_sha256=runner.inputs.hexdigest())
        except (ArithmeticError, AttributeError, LookupError, OSError, TypeError, ValueError,
                subprocess.SubprocessError) as exc:
            report[name] = dict(status="fail", reason=str(exc))
            print(f"{name}: {exc}", file=sys.stderr)
            failed = True
    print(json.dumps(report, indent=2, allow_nan=False))
    return int(failed)


if __name__ == "__main__":
    sys.exit(main())
