"""Replay fixed public Tethys time series. See verify_series.md. Offline by default."""
import argparse
from datetime import datetime, timedelta
import gzip
import hashlib
from http.client import HTTPException
from io import BytesIO
import json
from math import isfinite
from pathlib import Path
from statistics import fmean
import subprocess
import sys
from tempfile import TemporaryDirectory
import time
from urllib.error import HTTPError, URLError
from urllib.parse import urlsplit
from urllib.request import Request, urlopen
import zlib

from series_reference import check, close, selection, residual, wave_metrics
from series_climate import climate

ROOT = Path(__file__).resolve().parents[1]
LOCK = Path(__file__).with_name("series_sources.json")
DATA = ROOT / "browser/platform/modules/earthlab/samples.json"
LIMIT = 8 * 1024 * 1024
SELECTION = ("8443970", "1612340", "9447130")
RESIDUAL = ("1612340", "8518750", "8724580", "9447130")
HOSTS = {"api.tidesandcurrents.noaa.gov", "www.ndbc.noaa.gov",
         "www.ncei.noaa.gov", "noaadata.apps.nsidc.org", "star.nesdis.noaa.gov"}


def sha(data):
    return hashlib.sha256(data).hexdigest()


def read_limited(stream):
    data = stream.read(LIMIT + 1)
    check(0 < len(data) <= LIMIT, "Empty input or larger than 8 MiB")
    return data


def unpack(name, data):
    if name.endswith(".gz"):
        with gzip.GzipFile(fileobj=BytesIO(data)) as f:
            return read_limited(f)
    return data


class SourceError(Exception):
    """A public source is absent, unreachable, or differs from the lock."""


class Run:
    def __init__(self, cache, download, tmp):
        self.cache, self.download, self.tmp = cache, download, tmp
        self.lock = json.loads(LOCK.read_bytes())
        self.checked, self.built = {}, set()
        self.last_request = -2.0

    def source(self, name):
        spec = self.lock["inputs"][name]
        url = spec["url"]
        check(urlsplit(url).scheme == "https" and urlsplit(url).hostname in HOSTS,
              "Unexpected data provider")
        check(name == Path(name).name, "Invalid cache key")
        path = self.cache / name
        cached = path.exists()
        if cached:
            with path.open("rb") as f:
                body = read_limited(f)
        else:
            if not self.download:
                raise SourceError(f"Missing {name}. Supply the pinned file or use --download.")
            time.sleep(max(0, self.last_request + 2.0 - time.monotonic()))
            print("Downloading", name, file=sys.stderr, flush=True)
            req = Request(url, headers={"User-Agent": "Tethys-Reader-Replay/1.0",
                                        "Accept-Encoding": "identity"})
            try:
                with urlopen(req, timeout=60) as response:
                    check(response.geturl().startswith("https://"), "Expected HTTPS")
                    body = read_limited(response)
            except HTTPError as e:
                raise SourceError(f"Upstream HTTP {e.code} for {name}") from e
            except (URLError, OSError, HTTPException) as e:
                raise SourceError(f"Cannot retrieve {name} ({type(e).__name__})") from e
            finally:
                self.last_request = time.monotonic()
        try:
            data = unpack(name, body)
        except (OSError, EOFError, zlib.error) as e:
            raise SourceError(f"Unreadable gzip input {name}") from e
        digest = sha(data)
        if digest != spec["sha256"]:
            source = "Cached input" if cached else "Upstream response"
            raise SourceError(f"{source} differs for {name} (decoded SHA-256 {digest}). "
                              "Check file identity, response format and data revision.")
        if not cached:
            self.cache.mkdir(parents=True, exist_ok=True)
            with path.open("xb") as f:
                f.write(body)
        self.checked[name] = digest
        return data.decode("utf-8")

    def file(self, name, text):
        p = self.tmp / name
        p.write_text(text, encoding="utf-8", newline="\n")
        return p

    def cli(self, command, *args):
        if command not in self.built:
            proc = subprocess.run(["moon", "build", "cmd/"+command, "--target", "js",
                                   "--release", "--frozen"], cwd=ROOT, capture_output=True,
                                  timeout=180)
            check(proc.returncode == 0, f"Build failed. Run moon build cmd/{command} "
                  "--target js --release --frozen for diagnostics.")
            self.built.add(command)
        js = ROOT / "_build/js/release/build/cmd" / command / (command+".js")
        proc = subprocess.run(["node", js, "--detail", *args], cwd=ROOT,
                              capture_output=True, timeout=120)
        check(proc.returncode == 0, f"cmd/{command} rejected the input (exit {proc.returncode})")
        rows = [json.loads(line) for line in proc.stdout.splitlines()]
        check(rows and all(isinstance(r, dict) for r in rows), f"Invalid {command} output")
        return rows[0], rows[1:]

    def series(self, kind, *files):
        summary, rows = self.cli("series", "--kind="+kind, *files)
        expect = {"wave-spectrum": "wave_spectra"}.get(kind, kind.replace("-", "_"))
        check(summary["kind"] == expect, f"Unexpected summary for {kind}")
        return summary, rows


def utc(fields):
    return "-".join(fields[:3]) + " " + ":".join(fields[3:5])


def power(summary, rows, expected, unit):
    check(summary["unit"] == unit and len(expected) == summary["records"] == len(rows),
          "Power shape or unit mismatch")
    values, max_error = [], 0
    for (t, ref), row in zip(expected, rows):
        check(t == row["utc"], "Power time mismatch")
        close(row["power"], ref, "Power at "+t)
        if ref is not None:
            values.append(ref)
            max_error = max(max_error, abs(ref-row["power"]))
    check(len(values) == summary["valid"] and values, "Unexpected valid power count")
    close(summary["mean"], fmean(values), "Mean power")
    peak = max(values)
    close(summary["max"], peak, "Peak power")
    check(summary["max_utc"] == next(t for t, v in expected if v == peak),
          "Peak power time")
    # These are the published power comparison bounds in docs/series.md.
    bound = 1e-11 if unit == "W/m2" else 2e-10
    check(max_error < bound,
          f"Maximum {unit} difference {max_error:g} reaches published bound {bound:g}")
    return dict(summary, max_reference_difference=max_error)


def waves(run):
    """Compare parsed station fields and independently recomputed spectral moments by UTC."""
    met = run.source("44013h2024.txt.gz")
    spec = run.source("44013w2024.txt.gz")
    a, b = run.file("met.txt", met), run.file("spec.txt", spec)
    table, rows = run.series("waves", a)
    weather, wind = {}, []
    for line, row in zip(met.splitlines()[2:], rows, strict=True):
        f = line.split()
        t, speed = utc(f), float(f[6])
        check(row["utc"] == t and t not in weather, "Station timestamp mismatch")
        for key, raw in zip(("wvht_m", "dpd_s", "apd_s"), map(float, f[8:11])):
            close(row[key], None if raw == 99 else raw, key)
        weather[t] = row
        wind.append((t, None if speed == 99 else 1.225 * speed**3 / 2))
    check(table["count"] == len(weather), "Station row count")
    del rows
    wind_check = power(*run.series("wind-power", a), wind, "W/m2")
    del wind
    spectra, rows = run.series("wave-spectrum", b)
    lines = spec.splitlines()
    hz = list(map(float, lines[0].split()[6:]))
    check(len(hz) == 46, "Expected 46 physical bands after noise removal")
    comparisons = {"hm0_minus_wvht_m": ("hm0_m", "wvht_m"),
                   "tp_minus_dpd_s": ("tp_s", "dpd_s"),
                   "tm02_minus_apd_s": ("tm02_s", "apd_s")}
    pairs = {k: [] for k in comparisons}
    flux, ties, matched, complete = [], 0, 0, 0
    heights = []
    for line, row in zip(lines[1:], rows, strict=True):
        f = line.split()
        t = utc(f)
        check(t == row["utc"], "Spectrum time mismatch")
        expected, watts = wave_metrics(hz, list(map(float, f[6:])))
        flux.append((t, watts))
        m = row["metrics"]
        if expected is None:
            check(m is None, "Incomplete spectrum should have null metrics")
            continue
        complete += 1
        heights.append(expected["hm0_m"])
        for key in ("m0_m2", "m1_m2_hz", "m2_m2_hz2", "hm0_m", "tp_s", "tm01_s", "tm02_s", "peak_hz"):
            close(m[key], expected[key], key)
        check(m["peaks_hz"] == expected["peaks_hz"], "Spectral peaks")
        ties += len(m["peaks_hz"]) > 1
        if t in weather:
            matched += 1
            for name, (x, y) in comparisons.items():
                if m[x] is not None and weather[t][y] is not None:
                    pairs[name].append(abs(m[x]-weather[t][y]))
    del rows, weather
    check(spectra["records"] == len(flux) and spectra["complete"] == complete
          and spectra["incomplete"] == len(flux)-complete,
          "Spectrum coverage")
    close(spectra["mean_hm0_m"], fmean(heights), "Mean Hm0")
    close(spectra["max_hm0_m"], max(heights), "Peak Hm0")
    wave_check = power(*run.series("wave-power", b), flux, "W/m")
    check(all(pairs.values()), "No valid station and spectrum pairs")
    return dict(spectra=spectra, matched_utc=matched, tied_peaks=ties,
                absolute_differences={k: dict(n=len(v), mean=fmean(v), maximum=max(v))
                                      for k, v in pairs.items()},
                wind=wind_check, wave=wave_check)


def hourly(text, station, first, stop, forecast=False):
    doc = json.loads(text)
    if not forecast:
        check(doc["metadata"]["id"] == station, "Station identifier mismatch")
    rows = doc["predictions" if forecast else "data"]
    start = datetime.fromisoformat(first)
    n = (datetime.fromisoformat(stop)-start).days * 24
    levels, prev = [None] * n, -1
    for row in rows:
        when = datetime.strptime(row["t"], "%Y-%m-%d %H:%M")
        h = (when-start) // timedelta(hours=1)
        check(when.minute == 0 and prev < h < n, "Unexpected UTC time or order")
        if forecast:
            check(h == prev+1, "Non-contiguous predictions")
        else:
            check(row["f"] in ("0,0", "0,1", "1,0", "1,1"), "Unexpected flags")
        prev = h
        if forecast or (row["f"] == "0,0" and row["v"]):
            v = float(row["v"])
            check(isfinite(v) and abs(v) < 100, "Invalid water level")
            levels[h] = v
    check(rows and rows[0]["t"] == first+" 00:00" and prev == n-1,
          f"Source does not span the requested hours at {station}")
    return levels


def select_stations(run):
    reports = {}
    for st in SELECTION:
        raw = run.source(st+"-hourly_height-20230101-20231231.json")
        levels = hourly(raw, st, "2023-01-01", "2024-01-01")
        report, rows = run.series("tide-selection", run.file(st+".json", raw))
        check(report["station"] == st and report["epoch_utc"] == "2023-01-01 00:00",
              "Wrong selection station or start time")
        report["choices"] = selection(levels, report, rows)
        reports[st] = report
    totals = {key: sum(r[key] for r in reports.values())
              for key in ("windows", "selected7", "selected12", "unselected",
                          "scored_weeks", "complete_windows", "switches")}
    totals["scored_hours"] = sum((r["errors"] or {}).get("hours", 0) for r in reports.values())
    return dict(stations=reports, totals=totals)


def residual_stations(run, samples):
    reports = {}
    start = datetime(2024, 3, 1)
    for st in RESIDUAL:
        raw = run.source(st+"-hourly_height-20240101-20240307.json")
        pred = run.source(st+"-predictions-20240301-20240307.json")
        obs = hourly(raw, st, "2024-01-01", "2024-03-08")
        official = hourly(pred, st, "2024-03-01", "2024-03-08", True)
        check(obs == samples["tide"][st], f"Observed data differ from the workbench at {st}")
        report, rows = run.series("tides", run.file(st+".json", raw),
                                  run.file(st+"-pred.json", pred))
        times = [(start+timedelta(hours=i)).strftime("%Y-%m-%d %H:%M") for i in range(len(official))]
        check(report["station"] == st and [r["utc"] for r in rows] == times
              and report["start_utc"] == times[0] and report["end_utc"] == times[-1],
              "Tide UTC alignment")
        residual(obs, official, report, rows)
        reports[st] = report
    return dict(stations=reports, valid_hours=sum(r["evaluated"] for r in reports.values()),
                missing_hours=sum(r["residual"]["missing_hours"] for r in reports.values()),
                hourly_pairs=sum(r["residual"]["official"]["hourly_pairs"]
                                 for r in reports.values()))


CASES = ("offline", "waves", "selection", "residual", "heat", "ice", "level")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("case", choices=(*CASES, "all"), nargs="?",
                        help="Default offline, or all if --download is given")
    parser.add_argument("--cache", type=Path, default=ROOT / "_build/series-cache",
                        help="Directory of the named source files from series_sources.json")
    parser.add_argument("--download", action="store_true", help="Fetch only missing sources")
    parser.add_argument("--out", type=Path, help="New JSON file, default stdout")
    args = parser.parse_args()
    if args.out and (args.out.exists() or not args.out.parent.is_dir()):
        parser.error("Choose a new output file in an existing directory")
    if args.cache.exists() and not args.cache.is_dir():
        parser.error("The cache must be a directory")
    chosen = args.case or ("all" if args.download else "offline")
    cases = CASES if chosen == "all" else (chosen,)
    root = ROOT / "_build"
    root.mkdir(exist_ok=True)
    result = {"cases": {}}
    with TemporaryDirectory(prefix="series-", dir=root) as tmp:
        run = Run(args.cache, args.download, Path(tmp))
        result["toolchain"] = {
            "python": sys.version.split()[0],
            "node": subprocess.check_output(["node", "--version"], text=True).strip(),
            "moonc": subprocess.check_output(["moonc", "-v"], text=True).split()[0]}
        names = ("verify_series.py", "series_reference.py", "series_climate.py", LOCK.name)
        result["replay_sha256"] = {
            name: sha(LOCK.with_name(name).read_bytes().replace(b"\r\n", b"\n")) for name in names}
        for case in cases:
            try:
                if case == "waves":
                    summary = waves(run)
                elif case == "selection":
                    summary = select_stations(run)
                else:
                    raw = DATA.read_bytes().replace(b"\r\n", b"\n")
                    check(sha(raw) == run.lock["workbench_sha256"], "Workbench snapshot changed")
                    samples = json.loads(raw)
                    run.checked["workbench_samples"] = sha(raw)
                    summary = (residual_stations(run, samples) if case == "residual"
                               else climate(run, samples, case))
                result["cases"][case] = {"status": "pass", "result": summary}
            except SourceError as e:
                result["cases"][case] = {"status": "source_unavailable", "reason": str(e)}
            except (ArithmeticError, LookupError, ValueError, TypeError, OSError,
                    subprocess.SubprocessError) as e:
                reason = (type(e).__name__ if isinstance(e, (OSError, subprocess.SubprocessError))
                          else str(e))
                result["cases"][case] = {"status": "failed", "reason": reason}
            record = result["cases"][case]
            print(case, record["status"], record.get("reason", ""), file=sys.stderr)
        result["checked_sha256"] = run.checked
    text = json.dumps(result, indent=2, allow_nan=False)+"\n"
    if args.out:
        with args.out.open("x", encoding="utf-8", newline="\n") as f:
            f.write(text)
    else:
        sys.stdout.write(text)
    return int(any(row["status"] != "pass" for row in result["cases"].values()))


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        sys.exit(f"{type(error).__name__}: check the source checkout, toolchain, cache and output.")
