"""Independent fixed-point calendar and event calculations for verify_sst.py."""

from calendar import monthrange
from collections import defaultdict
from datetime import date, timedelta
from fractions import Fraction
from itertools import combinations
import re

DAY = timedelta(days=1)
UNITS = 10000  # NOAA SST precision in the selected daily columns
POOL = 30 * 11
FACTOR = 2 * 31 * POOL
DENOM = UNITS * FACTOR
SEASONS = ("DJF", "MAM", "JJA", "SON")


def check(condition, reason):
    if not condition:
        raise ValueError(reason)


def dates(first, last):
    return (first + i * DAY for i in range((last - first).days + 1))


def climatology(history):
    """Return exact daily [mean, high, low] in multiples of 1 / DENOM °C."""
    first, last = min(history), max(history)
    check(first == date(first.year, 1, 1) and last == date(first.year + 29, 12, 31)
          and len(history) == (last - first).days + 1, "Expected 30 complete baseline years")
    calendar = [(d.month, d.day) for d in dates(date(2001, 1, 1), date(2001, 12, 31))]
    groups = defaultdict(list)
    for d, value in history.items():
        check(type(value) is int and -3 * UNITS <= value <= 45 * UNITS, "Bad baseline SST")
        groups[d.month, d.day].append(value)
    raw = []
    for i in range(365):
        pool = sorted(x for j in range(i - 5, i + 6) for x in groups[calendar[j % 365]])
        check(len(pool) == POOL, "Bad climatology window")
        # Linear sample quantiles of 330 readings. Ranks are zero-based.
        # 329 * 0.90 = 296.1 and 329 * 0.10 = 32.9. Use a common
        # denominator of 330 for the quantiles and arithmetic mean.
        high = (9 * pool[296] + pool[297]) * 33
        low = (pool[32] + 9 * pool[33]) * 33
        raw.append((sum(pool), high, low))
    cycle = {}
    for i, key in enumerate(calendar):
        window = [raw[j % 365] for j in range(i - 15, i + 16)]
        cycle[key] = tuple(2 * sum(items) for items in zip(*window))
    cycle[2, 29] = tuple((a + b) // 2 for a, b in zip(cycle[2, 28], cycle[3, 1]))
    return cycle


def empty_tail():
    return dict(starts=0, event_days=0, category_days=[0] * 4, ungraded_days=0, bridge_days=0)


def daily(study, cycle):
    check(bool(study), "Missing study period")
    days = list(dates(min(study), max(study)))
    annual = {}
    anomaly, distances, mask = {}, {}, []
    for d in days:
        if d.year not in annual:
            annual[d.year] = dict(year=d.year, valid_days=0, missing_days=0,
                                  heat=empty_tail(), cold=empty_tail())
        value = study.get(d)
        if value is None:
            mask.append("_")  # missing observation or date
            annual[d.year]["missing_days"] += 1
            continue
        check(type(value) is int and -3 * UNITS <= value <= 45 * UNITS, "Bad study SST")
        annual[d.year]["valid_days"] += 1
        normal, upper, lower = cycle[d.month, d.day]
        t = value * FACTOR
        anomaly[d] = t - normal
        distances[d] = upper - normal, normal - lower
        # 1/DENOM = 4.89e-9 °C. The smallest nonzero difference in this
        # representation exceeds the project's 1e-10 °C tolerance.
        mask.append("H" if t > upper else "C" if t < lower else ".")
    return days, annual, anomaly, distances, "".join(mask)


def events(days, annual, anomaly, distances, mask):
    """Match complete hot/cold runs. A bridge needs 1 or 2 observed non-hits."""
    result = []
    for tail, label, sign, scale_index, pattern in (
        ("heat", "H", 1, 0, r"H{5,}(?:[.C]{1,2}H{5,})*"),
        ("cold", "C", -1, 1, r"C{5,}(?:[.H]{1,2}C{5,})*"),
    ):
        for match in re.finditer(pattern, mask):
            span = days[match.start():match.end()]
            annual[span[0].year][tail]["starts"] += 1
            grades = []
            for d, flag in zip(span, match.group(), strict=True):
                counts = annual[d.year][tail]
                counts["event_days"] += 1
                if flag != label:
                    counts["bridge_days"] += 1
                    continue
                width = distances[d][scale_index]
                if width <= 0:
                    counts["ungraded_days"] += 1
                    grades.append(0)
                    continue
                grade = min(4, (sign * anomaly[d]) // width)
                check(grade >= 1, "Impossible class for a threshold crossing")
                counts["category_days"][grade - 1] += 1
                grades.append(grade)
            peak = max(span, key=lambda d: sign * anomaly[d])
            result.append(dict(kind="marine_extreme", tail=tail, start=str(span[0]), end=str(span[-1]),
                               duration_days=len(span), threshold_days=len(grades), peak_date=str(peak),
                               peak_anomaly_c=anomaly[peak] / DENOM,
                               cumulative_c_days=sum(anomaly[d] for d in span) / DENOM,
                               max_category=None if 0 in grades else max(grades),
                               ungraded_days=grades.count(0)))
    return result


def decadal(values):
    """OLS with an intercept expressed in pairwise differences of actual years."""
    points = [(y, v) for y, v in sorted(values.items()) if v is not None]
    n = len(points)
    slope = None
    if n >= 3:
        pairs = [(b - a, y - x) for (a, x), (b, y) in combinations(points, 2)]
        slope = float(10 * sum(dx * dy for dx, dy in pairs) / sum(dx**2 for dx, _ in pairs))
    return dict(years=n, first_year=points[0][0] if n else None, last_year=points[-1][0] if n else None,
                mean=float(sum(v for _, v in points) / n) if n else None, per_decade=slope)


def period(values):
    return None if None in values else sum(values) / len(values)


def floating(x):
    return None if x is None else float(x)


def trend(meta, annual, anomaly):
    baskets = defaultdict(list)
    for d, departure in anomaly.items():
        baskets[d.year, d.month].append(departure)
    months = {}
    for y in annual:
        for m in range(1, 13):
            samples = baskets[y, m]
            if len(samples) >= (4 * monthrange(y, m)[1] + 4) // 5:
                months[y, m] = Fraction(sum(samples), DENOM * len(samples))
    rows, means, heat, cold = [], {}, {}, {}
    quarters = {season: {} for season in SEASONS}
    for y, stats in annual.items():
        values = [months.get((y, m)) for m in range(1, 13)]
        means[y] = period(values)
        quarters["DJF"][y] = period([months.get((y - 1, 12)), *values[:2]])
        for season, start in zip(SEASONS[1:], (2, 5, 8)):
            quarters[season][y] = period(values[start:start + 3])
        full = stats["valid_days"] == (date(y + 1, 1, 1) - date(y, 1, 1)).days
        heat[y] = stats["heat"]["event_days"] if full else None
        cold[y] = stats["cold"]["event_days"] if full else None
        rows.append(dict(kind="sst_year", year=y, valid_days=stats["valid_days"],
                         monthly_days=[len(baskets[y, m]) for m in range(1, 13)],
                         monthly_c=[floating(x) for x in values], anomaly_c=floating(means[y]),
                         seasonal_c=[floating(q[y]) for q in quarters.values()],
                         heat_days=heat[y], cold_days=cold[y]))
    summary = dict(kind="sst_trend", **meta, seasons=list(SEASONS), annual_c=decadal(means),
                   seasonal_c=[decadal(q) for q in quarters.values()],
                   heat_days=decadal(heat), cold_days=decadal(cold))
    return [summary, *rows]


def analyze(history, study, cycle):
    check(max(history) < min(study), "Study must follow baseline")
    days, annual, anomalies, widths, flags = daily(study, cycle)
    extremes = events(days, annual, anomalies, widths, flags)
    heat = [event for event in extremes if event["tail"] == "heat"]
    meta = dict(baseline_start=str(min(history)), baseline_end=str(max(history)),
                start=str(min(study)), end=str(max(study)))
    summary = dict(kind="marine_extremes", **meta, annual=list(annual.values()),
                   heat_events=len(heat), cold_events=len(extremes) - len(heat))
    common = ("start", "end", "duration_days", "peak_date", "peak_anomaly_c", "cumulative_c_days")
    rows = [dict(kind="marine_event", **{k: r[k] for k in common}, above_days=r["threshold_days"],
                 mean_anomaly_c=r["cumulative_c_days"] / r["duration_days"]) for r in heat]
    count = len(anomalies)
    hot = dict(kind="marine_heatwaves", **meta, valid_days=count, missing_days=len(days) - count,
               mean_anomaly_c=sum(anomalies.values()) / (DENOM * count) if count else None,
               above_days=flags.count("H"), event_count=len(rows),
               event_days=sum(r["duration_days"] for r in heat),
               longest_days=max((r["duration_days"] for r in rows), default=0),
               peak_anomaly_c=max((r["peak_anomaly_c"] for r in rows), default=None))
    return {"marine-extremes": [summary, *extremes], "marine-heatwaves": [hot, *rows],
            "sst-trend": trend(meta, annual, anomalies)}
