"""Small independent numeric checks for verify_series.py, limited to its fixed cases."""
from functools import lru_cache
from math import cos, sin, radians, fsum, sqrt, isclose, isfinite, pi
from statistics import fmean, pstdev


def check(condition, message):
    if not condition:
        raise ValueError(message)


def close(actual, expected, field, tol=1e-9):
    if expected is None:
        check(actual is None, f"{field}: expected a missing value")
        return
    check(type(actual) in (int, float) and isfinite(actual)
          and isclose(actual, expected, rel_tol=1e-11, abs_tol=tol),
          f"{field}: got {actual!r}, expected {expected!r}")


def slope(x, y):
    # Equal weights, actual times. Scaling to decades is the caller's choice.
    check(len(x) == len(y) and len(x) >= 3, "Not enough paired years")
    t, m = fmean(x), fmean(y)
    return fsum((i-t)*(v-m) for i, v in zip(x, y)) / fsum((i-t)**2 for i in x)


def solve(columns, values):
    """Pivoted normal equations for these well-sampled windows only.

    The MoonBit tidal solver uses streaming QR. Comparing with a second
    method catches changes in the time origin, weighting and regressors.
    """
    n = len(columns)
    check(all(len(c) == len(values) for c in columns), "Design length mismatch")
    a = [[0.0] * (n + 1) for _ in columns]
    for i, x in enumerate(columns):
        for j in range(i + 1):
            a[i][j] = a[j][i] = fsum(v*w for v, w in zip(x, columns[j]))
        a[i][n] = fsum(v*w for v, w in zip(x, values))
    for k in range(n):
        p = max(range(k, n), key=lambda i: abs(a[i][k]))
        a[p], a[k] = a[k], a[p]
        check(abs(a[k][k]) > 1e-8, "Singular reference fit")
        for i in range(k + 1, n):
            ratio = a[i][k] / a[k][k]
            for j in range(k + 1, n + 1):
                a[i][j] -= ratio * a[k][j]
    coef = [0.0] * n
    for i in reversed(range(n)):
        coef[i] = (a[i][n] - fsum(a[i][j]*coef[j] for j in range(i+1, n))) / a[i][i]
    return coef


# Published angular speeds, degrees per hour. M2 S2 N2 K1 O1 Q1 M4,
# followed by MN4 MS4 S4 MK3 M6. See tides/harmonic.mbt for NOAA links.
SPEEDS = (28.984104, 30.0, 28.43973, 15.041069, 13.943035, 13.398661,
          57.96821, 57.423832, 58.984104, 60.0, 44.025173, 86.95232)


@lru_cache(maxsize=2300)
def basis(h):
    return (1.0, *(f(radians(w*h)) for w in SPEEDS for f in (cos, sin)))


def fit(samples, n):
    pairs = [(h, v) for h, v in enumerate(samples) if v is not None]
    columns = list(zip(*(basis(h)[:2*n+1] for h, _ in pairs)))
    coef = solve(columns, [v for _, v in pairs])
    return lambda h: fsum(w*x for w, x in zip(coef, basis(h)))


def errors(deltas):
    return dict(hours=len(deltas), bias_m=fmean(deltas),
                mae_m=fmean(map(abs, deltas)), rmse_m=sqrt(fmean(v*v for v in deltas)),
                max_abs_m=max(map(abs, deltas)))


def compare_scores(actual, deltas, label):
    if not deltas:
        check(actual is None, label + " should have no scores")
        return
    for key, expected in errors(deltas).items():
        close(actual[key], expected, f"{label} {key}")


def selection(levels, report, detail):
    """Score consecutive 60+7+28 day windows, advancing 28 days per window."""
    week, train, stride = 7*24, 60*24, 28*24
    hold = train + week
    offsets = range(0, len(levels)-hold-stride+1, stride)
    check(len(detail) == report["windows"] == len(offsets), "Selection window count")
    check(report["tail_hours"] == (len(levels)-hold) % stride, "Selection tail")
    choices, by_lead = [], [[] for _ in range(4)]
    all_errors, scored, complete = [], 0, 0
    counts = [0]*4
    for offset, window in zip(offsets, detail):
        check(window["start_offset_hours"] == offset, "Wrong window offset")
        block = levels[offset:offset+hold+stride]
        n = sum(x is not None for x in block[:train])
        valid = [(h, block[h]) for h in range(train, hold) if block[h] is not None]
        check((n, len(valid)) == (window["training"], window["validation"]),
              "Training or validation coverage")
        choice = predict = None
        if n >= 1152 and len(valid) >= 135:
            rmse = {}
            for terms in (7, 12):
                model = fit(block[:train], terms)
                rmse[terms] = sqrt(fmean((model(h)-v)**2 for h, v in valid))
                close(window[f"validation_rmse{terms}_m"], rmse[terms], "Validation RMSE")
            choice = 12 if rmse[7] - rmse[12] > 1e-9 else 7
            predict = fit(block[:hold], choice)
        else:
            check(window["validation_rmse7_m"] is None and
                  window["validation_rmse12_m"] is None, "Unexpected validation score")
        check(window["selected_terms"] == choice, "Unexpected constituent selection")
        status = ("training_coverage" if n < 1152 else
                  "validation_coverage" if len(valid) < 135 else "ready")
        check(window["model_status"] == status, "Unexpected model state")
        choices.append(choice)
        check(len(window["weeks"]) == 4, "Expected four holdout weeks")
        window_errors, ok = [], 0
        for lead, row in enumerate(window["weeks"]):
            start = hold + week * lead
            obs = [(h, block[h]) for h in range(start, start+week) if block[h] is not None]
            check((row["lead_week"], row["test_offset_hours"], row["observed"])
                  == (lead+1, offset+start, len(obs)), "Holdout alignment")
            if predict is None or len(obs) < 135:
                check(row["status"] == ("no_model" if predict is None else "test_coverage")
                      and row["errors"] is None, "Missing week mishandled")
                continue
            check(row["status"] == "ok", "Unexpected unscored week")
            delta = [predict(h)-v for h, v in obs]
            compare_scores(row["errors"], delta, "Holdout")
            window_errors.extend(delta)
            by_lead[lead].extend(delta)
            counts[lead] += 1
            ok += 1
        check(window["scored_weeks"] == ok, "Window week count")
        compare_scores(window["errors"], window_errors, "Window")
        all_errors.extend(window_errors)
        scored += ok
        complete += ok == 4
    adjacent = [(a, b) for a, b in zip(choices, choices[1:]) if a and b]
    for key, value in dict(selected7=choices.count(7), selected12=choices.count(12),
                           unselected=choices.count(None), adjacent_selections=len(adjacent),
                           switches=sum(a != b for a, b in adjacent), scored_weeks=scored,
                           complete_windows=complete, refitted=sum(bool(c) for c in choices)).items():
        check(report[key] == value, f"Selection summary: {key}")
    compare_scores(report["errors"], all_errors, "All scored hours")
    check(len(report["leads"]) == 4, "Lead count")
    for i, lead in enumerate(report["leads"]):
        check(lead["lead_week"] == i+1 and lead["scored_weeks"] == counts[i], "Lead ordering or count")
        compare_scores(lead["errors"], by_lead[i], "Lead")
    return choices


def residual(observed, official, report, detail):
    start = len(observed) - len(official)
    check(len(detail) == report["predictions"] == len(official), "Prediction count")
    check(report["training"] == sum(x is not None for x in observed[:start]), "Training hours")
    model = fit(observed[:start], 7)
    output = {"official": [], "model": []}
    for i, (row, prediction) in enumerate(zip(detail, official)):
        measured = observed[start+i]
        close(row["observed_m"], measured, "Observed tide")
        for source, value in (("official", prediction), ("model", model(start+i))):
            close(row[source+"_m"], value, source)
            delta = None if measured is None else measured-value
            close(row[source+"_residual_m"], delta, source+" residual")
            if delta is not None:
                output[source].append((i, delta))
    n = len(output["official"])
    check(n == report["evaluated"] == report["residual"]["valid_hours"]
          and report["residual"]["missing_hours"] == len(official)-n, "Holdout coverage")
    for key, pairs in output.items():
        values = [x for _, x in pairs]
        stats = report["residual"][key]
        for name, value in dict(mean_m=fmean(values), std_m=pstdev(values),
                                min_m=min(values), max_m=max(values)).items():
            close(stats[name], value, key+" "+name)
        for name, target in (("min", min(values)), ("max", max(values))):
            hour = next(i for i, x in pairs if abs(x-target) <= 1e-12)
            check(detail[hour]["utc"] == stats[name+"_utc"], "Residual extremum time")
        changes = [(j, b-a) for (i, a), (j, b) in zip(pairs, pairs[1:]) if j == i+1]
        check(stats["hourly_pairs"] == len(changes), "Consecutive valid hours")
        peak = stats["max_hourly_change"]
        if changes:
            largest = max(abs(x) for _, x in changes)
            hour, delta = next((j, x) for j, x in changes if largest-abs(x) <= 1e-12)
            check((peak["from_utc"], peak["to_utc"]) ==
                  (detail[hour-1]["utc"], detail[hour]["utc"]), "Largest hourly change time")
            close(peak["change_m"], delta, "Hourly change")
        else:
            check(peak is None, "Unexpected hourly change")
        for name, expected in errors([-x for x in values]).items():
            if name != "hours":
                close(report[key][name], expected, key+" "+name)


def wave_metrics(hz, density):
    # Negative first spectral moment gives deep-water flux. The leading
    # 0.02 Hz noise bin was removed by the reader.
    if 999 in density:
        return None, None
    weights = [0.005 if f < 0.1 else 0.01 if f <= 0.35 else 0.02 for f in hz]
    energy = [v*w for v, w in zip(density, weights)]
    m0 = fsum(energy)
    m1 = fsum(f*e for f, e in zip(hz, energy))
    m2 = fsum(f*f*e for f, e in zip(hz, energy))
    minus_one = fsum(e/f for f, e in zip(hz, energy))
    largest = max(density)
    peaks = [f for f, v in zip(hz, density) if largest and v == largest]
    metrics = dict(m0_m2=m0, m1_m2_hz=m1, m2_m2_hz2=m2,
                   hm0_m=4*sqrt(m0), tm02_s=sqrt(m0/m2) if m2 else None,
                   tm01_s=m0/m1 if m1 else None, peak_hz=peaks[0] if len(peaks) == 1 else None,
                   tp_s=1/peaks[0] if len(peaks) == 1 else None, peaks_hz=peaks)
    return metrics, 1025 * 9.80665**2 / (4*pi) * minus_one
