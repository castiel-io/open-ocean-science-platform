"""Rebuild climate inputs from workbench samples or fixed NOAA/NSIDC products."""
import csv
from collections import defaultdict
from io import StringIO
from statistics import fmean

from series_reference import check, close, slope, solve


def heat(run, samples, original):
    texts = []
    for depth, rows in zip((700, 2000), samples["heat"], strict=True):
        table = ["YEAR WO WOse NH NHse SH SHse"]
        table.extend(str(y)+".500 "+" ".join(map(str, fields)) for y, *fields in rows)
        texts.append(run.source(f"h22-w0-{depth}m.dat") if original else "\n".join(table))
    report, rows = run.series("heat", run.file("upper.dat", texts[0]), run.file("full.dat", texts[1]))
    source = {}
    for depth, text in zip((700, 2000), texts):
        for line in text.splitlines()[1:]:
            when, *numbers = map(float, line.split())
            source[depth, int(when)] = [10*v for v in numbers]
    cols = ("world_zj", "world_se_zj", "north_zj", "north_se_zj", "south_zj", "south_se_zj")
    actual = {(r["bottom_m"], r["year"]): r for r in rows}
    check(len(actual) == len(rows) and actual.keys() == source.keys(), "Heat row identity")
    for k, fields in source.items():
        for field, expected in zip(cols, fields, strict=True):
            close(actual[k][field], expected, field)
    for depth, sample in zip((700, 2000), samples["heat"]):
        for year, *v in sample:
            for x, y in zip(source[depth, year], v, strict=True):
                close(x, 10*y, f"{depth} m sample in {year}")
    common = sorted({y for d, y in actual if d == 700} & {y for d, y in actual if d == 2000})
    check(common == list(range(2005, 2026)), "Unexpected common years")
    differences = {y: {field: actual[2000, y][field] - actual[700, y][field]
                       for field in cols[::2]} for y in common}
    slopes = {}
    check([k["bottom_m"] for k in report["layers"]] == [700, 2000], "Layer order")
    for field in cols[::2]:
        name = field[:-3]
        for layer in report["layers"]:
            depth = layer["bottom_m"]
            years = sorted(y for d, y in actual if d == depth)
            for window, times in (("all", years), ("common", common)):
                r = layer[window]
                check((r["start"], r["end"], r["years"]) == (times[0], times[-1], len(times)),
                      "Heat window mismatch")
                values = [source[depth, y][cols.index(field)] for y in times]
                close(r[name]["slope_zj_year"], slope(times, values), "Heat trend")
                close(r[name]["change_zj"], values[-1]-values[0], "Heat change")
        a, b = (k["common"][name]["slope_zj_year"] for k in report["layers"])
        slopes[name] = slope(common, [differences[y][field] for y in common])
        close(slopes[name], b-a, "Difference of common-window trends")
    return dict(layers=report["layers"], full_minus_upper_zj=differences,
                full_minus_upper_trend_zj_year=slopes)


def ice_input(region, month, samples):
    out = StringIO()
    writer = csv.writer(out, lineterminator="\n")
    writer.writerow(("year", "mo", "source_dataset", "region", "extent", "area"))
    for year, extent, area, ids in samples:
        source = ",".join(f"NSIDC-{i:04}" for i in ids) or "-9999"
        writer.writerow((year, int(month), source, region,
                         extent if extent is not None else -9999,
                         area if area is not None else -9999))
    return out.getvalue()


def ice(run, samples, original):
    data = samples["ice"]
    keys = sorted(data)
    paths = []
    for key in keys:
        region, month = key.split("_")
        name = key+"_extent_v4.0.csv"
        if original:
            lines = run.source(name).splitlines()
            # The archived series ends in November, including November 1978.
            # Preserve the original CSV representation of each retained row.
            keep = [lines[0]]
            metadata = []
            raw_rows = csv.reader(lines[1:], skipinitialspace=True)
            for line, fields in zip(lines[1:], raw_rows, strict=True):
                year, mo = map(int, fields[:2])
                check(mo == int(month) and fields[3] == region, "Unexpected month or hemisphere")
                if (1978, 11) <= (year, mo) <= (2026, 11):
                    keep.append(line)
                    ids = [] if fields[2] == "-9999" else [
                        int(code.removeprefix("NSIDC-")) for code in fields[2].split(",")]
                    metadata.append((year, ids))
            check(metadata == [(r[0], r[3]) for r in data[key]], "Ice year or source mismatch")
            text = "\n".join(keep)
        else:
            text = ice_input(region, month, data[key])
        paths.append(run.file(name, text))
    result = {}
    for first in (1981, 1991):
        last = first + 29
        report, rows = run.cli("seaice", f"--baseline={first},{last}", *paths)
        check(report["kind"] == "sea_ice" and len(report["periods"]) == len(keys)
              and (report["baseline_start"], report["baseline_end"]) == (first, last),
              "Sea ice period count")
        index = {(f'{r["region"]}_{r["month"]:02}', r["year"]): r for r in rows}
        check(len(index) == len(rows) == sum(len(data[k]) for k in keys), "Sea ice row count")
        selected, counts = {}, {}
        for period, key in zip(report["periods"], keys):
            check(key == f'{period["region"]}_{period["month"]:02}', "Region or month")
            for i, field in enumerate(("extent", "area"), 1):
                pairs = [(r[0], r[i]) for r in data[key] if r[i] is not None]
                years, values = zip(*pairs)
                base = fmean(v for y, v in pairs if first <= y <= last)
                trend = slope(years, values)*10
                m = period[field]
                check(m["valid_years"] == len(pairs)
                      and m["missing_years"] == len(data[key])-len(pairs)
                      and m["baseline_years"] == sum(first <= y <= last for y in years),
                      "Sea ice counts")
                counts[field] = counts.get(field, 0) + len(pairs)
                close(m["baseline_mkm2"], base, "Sea ice baseline")
                close(m["trend_mkm2_per_decade"], trend, "Sea ice trend")
                close(m["trend_pct_per_decade"], 100*trend/base, "Sea ice percent trend")
                check(m["minimum_year"] == years[values.index(min(values))], "Minimum year")
                for sample in data[key]:
                    row, x = index[key, sample[0]], sample[i]
                    check(row["reported"], "Missing date in ice data")
                    close(row[field+"_mkm2"], x, "Ice value")
                    close(row[field+"_anomaly_mkm2"], None if x is None else x-base, "Ice anomaly")
                    close(row[field+"_anomaly_pct"], None if x is None else 100*(x-base)/base,
                          "Ice percent anomaly")
            if key in ("N_09", "S_02"):
                selected[key] = period
        result[f"{first}-{last}"] = dict(tables=len(keys), rows=len(rows), valid=counts,
                                         examples=selected)
    return result


def level(run, samples, original):
    sample = samples["levels"]
    shared = None
    if original:
        raw = run.source("slr_sla_gbl_free_ref_90.csv")
        epochs, shared = [], 0
        reader = csv.reader(s for s in raw.splitlines() if not s.startswith("#"))
        next(reader)
        for stamp, *fields in reader:
            values = [float(x) for x in fields if x.strip()]
            shared += len(values) == 2
            epochs.append((float(stamp), fmean(values) if values else None))
    else:
        epochs = sample
        raw = "decimal_year,gmsl_mm\n" + "\n".join(f"{t},{v}" for t, v in sample)
    report, rows = run.cli("sealevel", "--baseline=1993,2012",
                           "--file="+str(run.file("levels.csv", raw)))
    check(report["kind"] == "sea_level" and report["epochs"] == len(epochs), "Level epochs")
    kept = [(t, v) for t, v in epochs if 1993 <= t < 2025]
    for (t, val), (st, expected) in zip(kept, sample, strict=True):
        check(t == st, "Sea level timestamp differs from workbench")
        close(val, expected, "Combined mission value")
    bins = defaultdict(list)
    for t, v in epochs:
        if v is not None:
            bins[int(t*12)].append(v)
    complete = {}
    for row in rows:
        y = row["year"]
        groups = [bins[12*y+i] for i in range(12)]
        means = [fmean(g) for g in groups if g]
        check(row["covered_bins"] == len(means), "Sea level coverage")
        value = None
        if len(means) == 12:
            complete[y] = value = fmean(means)
        close(row["level_mm"], value, "Annual mean")
    check(list(complete) == list(range(1993, 2025)), "Unexpected complete years")
    years, values = zip(*complete.items())
    base = fmean(complete[y] for y in range(1993, 2013))
    check(report["complete_years"] == len(complete)
          and report["first_complete_year"] == years[0]
          and report["last_complete_year"] == years[-1], "Sea level window")
    for row in rows:
        y = row["year"]
        close(row["anomaly_mm"], complete[y]-base if y in complete else None, "Annual anomaly")
    close(report["baseline_mm"], base, "Sea level baseline")
    close(report["change_mm"], values[-1]-values[0], "Change")
    close(report["linear_mm_per_year"], slope(years, values), "Linear trend")
    center = fmean(years)
    centered = [v-center for v in years]
    fit = solve([[1]*len(years), centered, [x*x for x in centered]], values)
    close(report["quadratic_acceleration_mm_per_year2"], 2*fit[2], "Acceleration")
    return dict(report, two_mission_epochs=shared, archived_epochs=len(kept))


def climate(run, samples, case):
    functions = {"heat": heat, "ice": ice, "level": level}
    if case == "offline":
        return {key: fn(run, samples, False) for key, fn in functions.items()}
    return functions[case](run, samples, True)
