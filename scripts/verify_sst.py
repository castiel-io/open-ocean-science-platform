"""Replay two Florida Keys series against Tethys using NOAA daily records."""

import argparse
from datetime import date
from decimal import Decimal
from hashlib import sha256
import json
from pathlib import Path
import re
import subprocess
import sys
from tempfile import TemporaryDirectory
from urllib.request import urlopen

from sst_reference import DAY, DENOM, UNITS, analyze, check, climatology, dates

ROOT = Path.cwd()
CLI = ROOT / "_build/js/release/build/cmd/series/series.js"
EARTHLAB = ROOT / "browser/platform/modules/earthlab"
URL = "https://coralreefwatch.noaa.gov/product/vs/data/florida_keys.txt"
MAX_BYTES = 4 * 1024**2
START, BREAK, END = date(1985, 1, 1), date(2015, 1, 1), date(2025, 12, 31)
SOURCE_PINS = {
    "SST@90th_HS": "6603df7c556169a2d08c051273ff6433c44c87766bd3c8e9deec6161e40f3d1c",
    "SST_MIN": "ea249497d099923fe8e55fca15e9e981b7072a38234529c89a593fd631497f0f",
}
KINDS = ("marine-heatwaves", "marine-extremes", "sst-trend")


def as_csv(records):
    def cell(v):
        return "" if v is None else f"{v / UNITS:.4f}"
    return ("date,sst_c\n" + "".join(f"{day},{cell(v)}\n" for day, v in sorted(records.items()))).encode("ascii")


def temperature(token):
    check(re.fullmatch(r"[+-]?\d{1,2}(?:\.\d{1,8})?", token), "Unexpected NOAA SST notation")
    scaled = Decimal(token) * UNITS
    check(int(scaled) == scaled and -3 * UNITS <= scaled <= 45 * UNITS,
          "Unexpected SST precision, range or missing value")
    return int(scaled)


def read_station(blob):
    lines = blob.decode("ascii").splitlines()
    titles = [line.strip() for line in lines if line.strip()]
    check(titles[:2] == ["Name:", "Florida Keys"], "Expected NOAA CRW Florida Keys")
    headers = [i for i, line in enumerate(lines) if line.split()[:3] == ["YYYY", "MM", "DD"]]
    check(len(headers) == 1, "Expected exactly one daily data header")
    names = lines[headers[0]].split()
    check(len(set(names)) == len(names) and {"SST_MAX", *SOURCE_PINS} <= set(names),
          "Unexpected NOAA CRW columns")
    columns = {k: {} for k in SOURCE_PINS}
    expected = START
    for line in lines[headers[0] + 1:]:
        row = line.split()
        if not row:
            continue
        check(len(row) >= 3 and row[0].isdigit(), "Unexpected daily row")
        day = date(*map(int, row[:3]))
        if not START <= day <= END:
            continue
        check(day == expected, f"Missing, duplicate or reordered date at {expected}")
        check(len(row) == len(names), f"Unexpected column count at {day}")
        values = {k: temperature(row[names.index(k)]) for k in (*SOURCE_PINS, "SST_MAX")}
        check(values["SST_MIN"] <= values["SST@90th_HS"] <= values["SST_MAX"],
              f"Inconsistent regional temperature range on {day}")
        for k in columns:
            columns[k][day] = values[k]
        expected += DAY
    check(expected == END + DAY, "Source does not cover the selected period")
    for key, records in columns.items():
        digest = sha256(as_csv(records)).hexdigest()
        check(digest == SOURCE_PINS[key],
              f"Historical revision for {key}: {digest}. Supply the matching NOAA snapshot.")
    return columns


def obtain(source, download):
    if not source.exists() and download:
        with urlopen(URL, timeout=60) as response:
            check(response.status == 200 and response.url.startswith("https://"),
                  "Expected an HTTPS NOAA response")
            blob = response.read(MAX_BYTES + 1)
        check(len(blob) <= MAX_BYTES, "Oversized station file")
        records = read_station(blob)
        source.parent.mkdir(parents=True, exist_ok=True)
        with source.open("xb") as out:
            out.write(blob)
        return records
    check(source.is_file() and source.stat().st_size <= MAX_BYTES,
          "Missing or oversized NOAA input. Supply --source FILE or use --download.")
    return read_station(source.read_bytes())


def compare(got, expected, location, metrics):
    if isinstance(expected, dict):
        check(isinstance(got, dict) and expected.keys() == got.keys(), f"Wrong fields at {location}")
        for key in expected:
            compare(got[key], expected[key], f"{location}.{key}", metrics)
    elif isinstance(expected, list):
        check(isinstance(got, list) and len(got) == len(expected), f"Wrong count at {location}")
        for i, item in enumerate(expected):
            compare(got[i], item, f"{location}[{i}]", metrics)
    elif type(expected) is float:
        check(type(got) in (int, float), f"Expected numeric value at {location}")
        err = abs(got - expected)
        check(err <= 1e-9, f"Disagreement at {location}, got {got}, expected {expected}")
        metrics["max_abs"] = max(metrics["max_abs"], err)
        metrics["floating_values"] += 1
    else:
        check(type(got) is type(expected) and got == expected, f"Wrong value at {location}")
        metrics["exact_values"] += 1


def measure():
    return dict(exact_values=0, floating_values=0, max_abs=0.0)


def run_cli(work, kind, baseline, study, reject=False):
    left, right = work / "baseline.csv", work / "study.csv"
    left.write_bytes(baseline)
    right.write_bytes(study)
    process = subprocess.run(["node", CLI, "--kind=" + kind, "--detail", left, right],
                             cwd=ROOT, timeout=45, capture_output=True)
    if reject:
        check(process.returncode == 2 and process.stderr and not process.stdout,
              f"Expected {kind} input rejection")
        return None
    check(process.returncode == 0 and process.stdout, f"Failed running {kind}")
    return [json.loads(line) for line in process.stdout.splitlines()]


def verify_case(work, history, study, cycle, metrics):
    expected = analyze(history, study, cycle)
    baseline, observed = as_csv(history), as_csv(study)
    for kind in KINDS:
        actual = run_cli(work, kind, baseline, observed)
        compare(actual, expected[kind], kind, metrics)
    return expected


def summarize(results):
    extreme, *events = results["marine-extremes"]
    climate = results["marine-heatwaves"][0]
    trend, first, second, *_ = results["sst-trend"]
    summary = {}
    for key in ("heat", "cold"):
        totals = [row[key] for row in extreme["annual"]]
        selected = [row for row in events if row["tail"] == key]
        summary[key] = dict(events=len(selected), days=sum(r["event_days"] for r in totals),
                            cross_year=sum(r["start"][:4] != r["end"][:4] for r in selected),
                            bridge_days=sum(r["bridge_days"] for r in totals),
                            ungraded=sum(r["ungraded_days"] for r in totals),
                            category_days=[sum(r["category_days"][i] for r in totals) for i in range(4)])
    summary["above_days"] = climate["above_days"]
    summary["longest_heat_days"] = climate["longest_days"]
    summary["anomaly_c_per_decade"] = dict(annual=trend["annual_c"]["per_decade"],
                                             **{s: r["per_decade"] for s, r in
                                                zip(trend["seasons"], trend["seasonal_c"], strict=True)})
    summary["event_days_per_decade"] = {t: trend[t + "_days"]["per_decade"] for t in ("heat", "cold")}
    summary["winter"] = dict(years=trend["seasonal_c"][0]["years"],
                             first_available=trend["seasonal_c"][0]["first_year"],
                             first_djf_c=first["seasonal_c"][0], second_djf_c=second["seasonal_c"][0])
    return summary


def month_control():
    # Label each month with a known anomaly. Omit all of 2017 to expose
    # regressions which compress the time axis. Blank days and omitted dates
    # alternate at and below the 80% threshold in common and leap years.
    keep = {(2015, 1): 25, (2015, 2): 23, (2015, 4): 24,
            (2016, 1): 24, (2016, 2): 24, (2016, 4): 23,
            (2020, 2): 23, (2021, 2): 22}
    study = {}
    for d in dates(BREAK, date(2022, 12, 31)):
        if d.year == 2017:
            continue
        if d.day > keep.get((d.year, d.month), 31):
            if d.day % 2:
                study[d] = None
        else:
            study[d] = (20 + d.year - BREAK.year) * UNITS + d.month * (UNITS // 10)
    return study


def verify_controls(work):
    metrics = measure()
    history = {d: 20 * UNITS for d in dates(START, BREAK - DAY)}
    flat = climatology(history)
    monthly = verify_case(work, history, month_control(), flat, metrics)
    trend, *rows = monthly["sst-trend"]
    cases = {row["year"]: row for row in rows}
    for year, m, count, ok in (
        (2015, 1, 25, True), (2016, 1, 24, False), (2015, 2, 23, True), (2021, 2, 22, False),
        (2016, 2, 24, True), (2020, 2, 23, False), (2015, 4, 24, True), (2016, 4, 23, False),
    ):
        row = cases[year]
        check(row["monthly_days"][m - 1] == count and (row["monthly_c"][m - 1] is not None) == ok,
              "Wrong month boundary")
    check(cases[2015]["seasonal_c"][0] is None and cases[2015]["anomaly_c"] == 0.65
          and cases[2015]["heat_days"] is None and cases[2017]["valid_days"] == 0
          and cases[2018]["seasonal_c"][0] is None
          and abs(cases[2019]["seasonal_c"][0] - (4.2 + 4.1 + 4.2) / 3) < 1e-12
          and trend["annual_c"]["years"] == 4 and trend["annual_c"]["per_decade"] == 10,
          "Wrong handling of gaps, DJF or year spacing")
    check(all(r["max_category"] is None for r in monthly["marine-extremes"][1:]),
          "Flat climatology must not assign categories")

    # Fifteen years each at 20 and 22 °C give an exact mean of 21, high
    # threshold of 22 and low of 20. Varying leap-day values have no effect.
    for day in history:
        if day.year >= 2000:
            history[day] = 22 * UNITS
        if (day.month, day.day) == (2, 29):
            history[day] = 40 * UNITS
    cycle = climatology(history)
    check(set(cycle.values()) == {(21 * DENOM, 22 * DENOM, 20 * DENOM)}, "Leap-day leakage")
    hot = [22.5, 23, 24, 25, 26]
    cold = [19.5, 19, 18, 17, 16]
    values = hot + [22, 20] + hot + [None] + cold + [None] + cold + [21] * 3 + hot[:4] + [22] + hot
    start = date(2015, 12, 26)
    study = {start + i * DAY: None if x is None else int(x * UNITS) for i, x in enumerate(values)}
    del study[start + 18 * DAY]
    mixed = verify_case(work, history, study, cycle, metrics)
    annual, *events = mixed["marine-extremes"]
    check([r["duration_days"] for r in events] == [12, 5, 5, 5] and
          [r["max_category"] for r in events] == [4] * 4 and
          annual["annual"][0]["heat"]["event_days"] == 6 and
          annual["annual"][1]["heat"]["bridge_days"] == 1 and
          mixed["marine-heatwaves"][0]["above_days"] == 19,
          "Bridge, threshold, cross-year or short-run mismatch")
    check(mixed["sst-trend"][0]["annual_c"]["years"] == 0, "Unexpected full year")
    tiny = {d: 21 * UNITS for d in dates(BREAK, date(2016, 12, 31))}
    pair = verify_case(work, history, tiny, cycle, metrics)
    check(pair["sst-trend"][0]["annual_c"]["years"] == 2 and
          pair["sst-trend"][0]["annual_c"]["per_decade"] is None,
          "A two-point slope must be withheld")
    baseline = as_csv(history)
    samples = as_csv(dict(list(tiny.items())[:5]))
    # Inputs allow eight fractional digits. Only the 11-day window centered
    # on Jan 15 contains all 297 low and 33 high readings. Adjacent windows
    # have at most 270 lows and 30 highs so their 90th percentile is 22.
    # Smoothing therefore puts the five study days either 1e-9/31 or
    # 4e-9/31 °C above the threshold, on opposite sides of the tolerance.
    for top, count in (("22.00000008", 0), ("22.00000005", 1)):
        def reading(day):
            if day.month == 1 and 10 <= day.day <= 20:
                return "21.99999999" if day.year < 2012 else top
            return "22"
        control = "date,sst_c\n" + "".join(f"{d},{reading(d)}\n" for d in history)
        output = run_cli(work, "marine-heatwaves", control.encode("ascii"), samples.replace(b"21.0000", b"22"))[0]
        check(output["event_count"] == count, "Wrong near-threshold tolerance")
    incomplete = dict(history)
    del incomplete[date(2000, 2, 29)]
    rejects = ((as_csv(incomplete), samples), (baseline, samples + samples.splitlines(keepends=True)[-1]),
               (baseline, as_csv({BREAK - DAY: 20 * UNITS})), (baseline, samples.replace(b"21.0000", b"46")))
    for b, s in rejects:
        run_cli(work, "sst-trend", b, s, reject=True)
    return dict(month_boundaries=8, djf_2019_c=cases[2019]["seasonal_c"][0],
                gap_adjusted_c_per_decade=trend["annual_c"]["per_decade"],
                event_durations_days=[r["duration_days"] for r in events],
                tolerance_cases=2, rejected_inputs=len(rejects), comparisons=metrics)


def workbench(history, study, cycle):
    # Only the HotSpot-selected series is shipped in this workbench example.
    sample = json.loads((EARTHLAB / "samples.json").read_bytes())["sst"]
    check(sample == [v / UNITS for v in (*history.values(), *study.values())],
          "Workbench source disagrees with NOAA HotSpot-selected SST")
    offsets = [-1.5, 0.0, 0.1]
    helper = Path(__file__).with_name("sst_workbench.mjs")
    process = subprocess.run(["node", helper], input=json.dumps(offsets).encode("ascii"),
                             stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=60)
    check(not process.returncode, "Cannot run the workbench climate module")
    report, metrics = [], measure()
    for offset, output in zip(offsets, json.loads(process.stdout), strict=True):
        adjusted = {d: t + round(offset * UNITS) for d, t in study.items()}
        annual = analyze(history, adjusted, cycle)["marine-extremes"][0]["annual"]
        event_days = [[[year["year"], year[key]["event_days"]] for year in annual]
                      for key in ("heat", "cold")]
        for stats, year_data in zip(annual, output, strict=True):
            y = stats["year"]
            points = [[], [], []]
            for i, d in enumerate(dates(date(y, 1, 1), date(y, 12, 31)), 1):
                _, hi, lo = cycle[d.month, d.day]
                for curve, value in zip(points, (adjusted[d] / UNITS, hi / DENOM, lo / DENOM)):
                    curve.append([i, value])
            numbers = [stats["heat"]["starts"], stats["heat"]["event_days"], stats["cold"]["event_days"],
                       max(point[1] for point in points[0])]
            expected = dict(metrics=numbers, daily=points, annual=event_days)
            compare(year_data, expected, f"climate[{offset}][{y}]", metrics)
        report.append(dict(offset_c=offset, years=len(annual), heat_days=sum(r[1] for r in event_days[0]),
                           cold_days=sum(r[1] for r in event_days[1])))
    return dict(sample_days=len(sample), study_days=len(study), scenarios=report, comparisons=metrics)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, default=ROOT / "_build/science/florida_keys.txt",
                        help="Local NOAA station file. Existing files are never overwritten.")
    parser.add_argument("--download", action="store_true", help="Fetch a missing station file from NOAA")
    parser.add_argument("--controls-only", action="store_true", help="Run synthetic checks without NOAA data")
    parser.add_argument("--workbench", action="store_true", help="Also check the workbench sample and offsets")
    args = parser.parse_args()
    if args.controls_only and (args.download or args.workbench):
        parser.error("--controls-only cannot be combined with --download or --workbench")
    check(CLI.is_file(), "Build cmd/series for JS release first")
    records = {} if args.controls_only else obtain(args.source, args.download)
    result = {}
    with TemporaryDirectory(dir=ROOT / "_build") as temp:
        work = Path(temp)
        result["controls"] = verify_controls(work)
        for indicator, values in records.items():
            history = {d: x for d, x in values.items() if d < BREAK}
            study = {d: x for d, x in values.items() if d >= BREAK}
            check((len(history), len(study)) == (10957, 4018), "Wrong analysis period")
            cycle = climatology(history)
            metrics = measure()
            reference = verify_case(work, history, study, cycle, metrics)
            result[indicator] = dict(baseline_days=len(history), study_days=len(study),
                                     **summarize(reference), comparisons=metrics)
            if indicator == "SST@90th_HS" and args.workbench:
                result["workbench"] = workbench(history, study, cycle)
    print(json.dumps(result, indent=2, allow_nan=False))


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, IndexError, TypeError, subprocess.SubprocessError) as exc:
        reason = "Check file paths, source access and Node.js." if isinstance(exc, OSError) else str(exc)
        print("SST verification failed:", reason, file=sys.stderr)
        sys.exit(1)
