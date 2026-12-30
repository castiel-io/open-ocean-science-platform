"""Monthly light and chlorophyll checks, and exact intervals along estuary transects."""
import csv
from datetime import datetime
from hashlib import sha256
from math import isclose
from decimal import Decimal as D, localcontext
from fractions import Fraction as F
from random import Random
from statistics import median


def optics(c):
    demo = c.rows()
    c.equal("demo length", len(demo), 48)
    c.equal("demo flags", [i for i, row in enumerate(demo) if row["elevated"]], [40])
    c.equal("August missing", demo[43]["fold"], None)
    c.equal("higher threshold", c.rows("--factor=3")[40]["elevated"], False)
    # Seven, eight and nine valid reference years, zero median, threshold equality,
    # and independent gaps in the two channels.
    chl, kd = [], []
    for i in range(204):
        year, m = divmod(i, 12)
        value = D((7*year+3*m) % 17 + 1)/4
        if m == 0 and year < 10:
            value = D(0)
        if (m in (1, 2, 3) and year < 4-m) or i == 171:
            value = None
        if m == 4:
            value = D(1 if year < 10 else 2)
        chl.append(value)
        kd.append(None if i % 23 == 0 else D((11*i) % 37)/100)
    report = months(c, chl, kd)
    c.text("--chl=1,2,3", "--kd=1,2", reject=True)
    extra = "skipped (no --modis-cache)"
    if c.args.modis_cache:
        chl, a = pixel(c.args.modis_cache, "erdMH1chlamday", "chlorophyll", "mg m-3")
        kd, b = pixel(c.args.modis_cache, "erdMH1kd490mday", "k490", "m-1")
        extra = months(c, chl, kd, "supplied_")
        extra.update(chlorophyll_sha256=a, k490_sha256=b)
    return dict(demo_months=len(demo), new_synthetic=report, supplied_pixel=extra)


def pixel(folder, product, variable, unit):
    """One ERDDAP grid point per calendar month. File identity remains the reader's choice."""
    file = folder / (product + ".csv")
    if not file.is_file() or file.stat().st_size > 65536:
        raise ValueError(f"missing or oversized {file.name}")
    data = file.read_bytes()
    lines = list(csv.reader(data.decode("utf-8-sig").splitlines()))
    if (len(lines) != 206 or lines[0] != ["time", "latitude", "longitude", variable]
            or lines[1] != ["UTC", "degrees_north", "degrees_east", unit]):
        raise ValueError(f"{file.name} needs ERDDAP names, units and 204 months")
    series = []
    for i, (stamp, lat, lon, raw) in enumerate(lines[2:]):
        moment = datetime.fromisoformat(stamp.removesuffix("Z"))
        if (not stamp.endswith("Z") or (moment.year, moment.month) != (2003+i//12, i%12+1)
                or not isclose(float(lat), 36.8125, abs_tol=1e-5)
                or not isclose(float(lon), -122.104164, abs_tol=1e-5)):
            raise ValueError(f"{file.name} line {i+3} has wrong UTC month or location")
        x = None if raw in ("NaN", "") else D(raw)
        if x is not None and (not x.is_finite() or x < 0 or x > (100 if variable == "k490" else 1000)):
            raise ValueError(f"{file.name} line {i+3} has invalid {variable}")
        series.append(x)
    if not any(x is not None for x in series):
        raise ValueError(f"{variable} has no valid samples")
    return series, sha256(data).hexdigest()


def months(c, chl, kd, prefix=""):
    def pack(a):
        return ",".join("NA" if x is None else str(x) for x in a)

    rows = c.rows("--chl="+pack(chl), "--kd="+pack(kd), "--start=2003", "--baseline=10")
    flagged, missing = [], 0
    with localcontext() as ctx:
        ctx.prec = 45
        for i, row, x, k in zip(range(204), rows, chl, kd, strict=True):
            y, m = divmod(i, 12)
            c.equal("month", (row["year"], row["month"]), (2003+y, m+1))
            c.equal("period", row["reference"], y < 10)
            base = [q for q in chl[m:120:12] if q is not None]
            c.equal("coverage", row["n"], len(base))
            mid = median(base) if len(base) >= 8 else None
            ratio = x/mid if i >= 120 and x is not None and mid else None
            c.equal("flag", row["elevated"], None if ratio is None else ratio >= 2)
            if row["elevated"]:
                flagged.append(f"{2003+y}-{m+1:02d}")
            missing += i >= 120 and row["elevated"] is None
            targets = {"median_mg_m3": mid, "fold": ratio}
            if k is None:
                c.equal("missing Kd", row["light"], None)
            else:
                targets["fraction"] = (-10*k).exp()
                targets["one_percent_m"] = D(100).ln()/k if 100*k >= D(100).ln() else None
            for key, ref in targets.items():
                actual = (row["light"] if key in ("fraction", "one_percent_m") else row)[key]
                if ref is None:
                    c.equal(key, actual, None)
                else:
                    c.near(prefix+key, actual, float(ref), 2e-13 if key == "one_percent_m" else 1e-14)
    return dict(months=len(rows), elevated=len(flagged), undecided=missing, flagged=flagged)


def intervals(points, river, sea, limit):
    """Clip each valid piece of a linear salinity curve. Union with eligible points."""
    valid = {x: s for x, s in points if s is not None and river <= s <= sea}
    parts = [(x, x) for x, s in valid.items() if s <= limit]
    covered = 0
    for (x, a), (y, b) in zip(points, points[1:]):
        if x not in valid or y not in valid or y-x > 5:
            continue
        covered += y-x
        if max(a, b) <= limit:
            parts.append((x, y))
        elif min(a, b) <= limit:
            z = x + (limit-a)*(y-x)/(b-a)
            parts.append((x, z) if a < b else (z, y))
    spans = []
    for left, right in sorted(parts):
        if spans and left <= spans[-1][1]:
            spans[-1][1] = max(spans[-1][1], right)
        else:
            spans.append([left, right])
    return covered, spans


def estuary(c):
    demo = c.one("--demo")
    c.equal("demo km", (demo["covered_km"], demo["plume_km"]), (25, 17))
    c.equal("demo spans", [(p["start_km"], p["end_km"]) for p in demo["spans"]], [(0, 13), (28, 32)])
    gap = c.one("--line=0:NA,1:15,2:46,3:22,28:25")
    c.equal("no coverage", gap["plume_km"], None)
    c.equal("bounds", [(p["start_type"], p["end_type"]) for p in gap["spans"]],
            [("missing", "outside"), ("outside", "gap"), ("gap", "edge")])
    count = 0
    for i in range(36):
        rng = Random(1911+i)
        river, sea, threshold = i % 3, 35, F(1+i%4, 4)
        limit = sea - threshold*(sea-river)
        points, x = [], 0
        for j in range(128):
            x += 0 if not j else (6 if j % 17 == 0 else 1 + int(4*rng.random()))
            s = None if j % 19 == 0 else (limit if j % 11 == 0 else F(int(81*rng.random()), 2))
            points.append((x, s))
        line = ",".join(f"{x}:" + ("NA" if s is None else str(float(s))) for x, s in points)
        # Prescribe inflow and outflow, then synthesize the corresponding exchange inputs.
        k, scale = 1 + i % 5, F(100+i, 7)
        qr, si, so = (6-k)*scale, river+30, river+5*k
        report, *stations, exchange = c.rows(
            "--line="+line, f"--endmembers={river},{sea}", "--max-gap=5", "--detail",
            f"--threshold={float(threshold)}", f"--exchange={float(qr)},{si},{so}")
        prev = None
        for (x, s), station in zip(points, stations, strict=True):
            c.equal("km", station["km"], x)
            if s is None or not river <= s <= sea:
                c.equal("invalid", station["status"], "missing" if s is None else "outside")
                c.equal("fraction", station["fresh_fraction"], None)
                c.equal("gradient", station["gradient_per_km"], None)
                prev = None
                continue
            c.equal("class", station["status"], "plume" if s <= limit else "ambient")
            c.near("fraction", station["fresh_fraction"], float((sea-s)/(sea-river)), 1e-14)
            if prev and x-prev[0] <= 5:
                slope = (s-prev[1])/(x-prev[0])
                c.near("gradient_per_km", station["gradient_per_km"], float(slope), 1e-13)
            else:
                c.equal("no gradient", station["gradient_per_km"], None)
            prev = x, s
        c.equal("stations", report["stations"], len(points))
        covered, spans = intervals(points, river, sea, limit)
        c.equal("coverage", report["covered_km"], covered)
        c.near("plume_km", report["plume_km"], float(sum(y-x for x, y in spans)), 5e-13)
        for span, (left, right) in zip(report["spans"], spans, strict=True):
            c.near("start_km", span["start_km"], float(left), 5e-13)
            c.near("end_km", span["end_km"], float(right), 5e-13)
        count += len(spans)
        qi, qo = exchange["inflow_m3_s"], exchange["outflow_m3_s"]
        c.near("inflow_m3_s", qi, float(k*scale), 2e-11)
        c.near("outflow_m3_s", qo, float(6*scale), 2e-11)
        c.near("volume_residual_m3_s", qo-qi, float(qr), 2e-11)
        c.near("salt_tracer_residual_m3_s", qo*so-qi*si, float(qr)*river, 2e-10)
    c.text("--line=0:5,0:6", reject=True)
    c.text("--line=0:5,1:10", "--exchange=200,32,32", reject=True)
    return dict(new_transects=36, stations=36*128, spans=count)
