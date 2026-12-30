"""Reconstruct Argo sampling, water properties and summaries without Tethys code."""

from bisect import bisect_left
from itertools import groupby, pairwise
from math import atan2, cos, fsum, hypot, radians, sin
import subprocess

from bgc_io import check

FILL = 99999


def reference(executable, samples):
    """Input rows are (pressure, latitude) or (pressure, latitude, SP, t, longitude)."""
    if not samples:
        return []
    lines = []
    for row in samples:
        water = len(row) == 5
        check(water or len(row) == 2, "Invalid GSW-C input width")
        fields = row if water else (*row, 0, 0, 0)
        lines.append(" ".join(map(str, [int(water), *fields])))
    output = subprocess.run([executable], input="\n".join(lines) + "\n", text=True,
                            capture_output=True, timeout=45)
    check(output.returncode == 0, f"GSW-C stopped (exit {output.returncode})")
    data = [tuple(map(float, line.split())) for line in output.stdout.splitlines()]
    check(len(data) == len(samples), "GSW-C returned an incomplete batch")
    for result, row in zip(data, samples, strict=True):
        check(len(result) == (1 if len(row) == 2 else 6) and all(abs(x) < 1e6 for x in result),
              "Invalid GSW-C reference value")
    return data


def observed(cast, *required):
    check(cast.nprof == 1 and all(cast.modes[0].get(k) == "D" for k in required),
          "Expected one profile with delayed parameters")
    lat, lon, day = (cast.row(k)[0] for k in ("LATITUDE", "LONGITUDE", "JULD"))
    tq = cast.text("JULD_QC")
    check(cast.text("POSITION_QC") == "1" and tq in ("1", "8") and
          abs(lat) <= 90 and abs(lon) <= 180 and abs(day) < FILL, "Bad location or time")
    return dict(wmo=cast.wmo, cycle=cast.cycle, direction=cast.direction, slots=cast.nlevels,
                lat=lat, lon=lon, juld=day, time_qc=int(tq))


def adjusted(cast, name):
    var = name + "_ADJUSTED"
    return list(zip(cast.series(var), cast.series(var + "_QC"),
                    cast.series(var + "_ERROR"), strict=True))


def channel(cast, name):
    return zip(adjusted(cast, name), cast.series(name + "_dPRES"),
               cast.series(name), cast.series(name + "_QC"), strict=True)


def absent(sample):
    (value, qc, error), offset, raw, flag = sample
    return value == error == offset == raw == FILL and not (qc + flag).strip(" \0")


def sensor_issue(key, sample):
    (v, qc, err), offset, _, _ = sample
    if v == FILL:
        return key + "_missing"
    if qc != "1":
        return key + "_qc"
    if not 0 <= err < FILL:
        return key + "_error"
    if offset != 0:
        return key + "_pressure"
    if not 0 <= v < FILL or (key == "doxy" and v > 600):
        return key + "_range"
    return None


def hydro_issue(pressure, temp, salt):
    if any(x == FILL for x, _, _ in (pressure, temp, salt)):
        return "missing"
    if pressure[1] != "1" or temp[1] not in "18" or salt[1] not in "18":
        return "qc"
    if not (0 <= pressure[0] <= 10000 and -2.5 <= temp[0] <= 40 and 2 <= salt[0] <= 41):
        return "range"
    if not all(0 <= err < FILL for _, _, err in (pressure, temp, salt)):
        return "error"
    return None


def oxygen_profile(cast, exe):
    meta = observed(cast, "PRES", "TEMP", "PSAL", "DOXY")
    ptso = zip(adjusted(cast, "PRES"), adjusted(cast, "TEMP"), adjusted(cast, "PSAL"),
               channel(cast, "DOXY"), strict=True)
    rejected, keep, inputs = [], {}, []
    unsampled = 0
    for i, (p, t, s, oxy) in enumerate(ptso):
        if absent(oxy):
            unsampled += 1
            continue
        reason = sensor_issue("doxy", oxy) or hydro_issue(p, t, s)
        if reason:
            rejected.append(dict(index=i, reason=reason))
            continue
        inputs.append((p[0], meta["lat"], s[0], t[0], meta["lon"]))
        keep[i] = dict(index=i, p_dbar=p[0], t90_c=t[0], sp=s[0], temp_qc=int(t[1]),
                       psal_qc=int(s[1]), oxygen_umol_kg=oxy[0][0], oxygen_error_umol_kg=oxy[0][2])
    for level, water in zip(keep.values(), reference(exe, inputs), strict=True):
        z, sa, ct, sigma, rho, eq = water
        q = level["oxygen_umol_kg"]
        # 31.9988 g/mol, 10^-6 mol/µmol, 1000 mg/g and 1000 L/m³.
        level.update(depth_m=z, sa_g_kg=sa, ct_c=ct, sigma0_kg_m3=sigma,
                     density_kg_m3=rho, oxygen_mg_l=q * rho * 31.9988 / 1e6,
                     saturation_pct=100 * q / eq, aou_umol_kg=eq - q)
    chla = None
    mode = cast.modes[0].get("CHLA")
    if mode:
        chla = dict(mode=mode, accepted=0, unsampled=None, samples=[], rejected=[])
        if mode == "D":
            chla["unsampled"] = 0
            for i, sample in enumerate(channel(cast, "CHLA")):
                if absent(sample):
                    chla["unsampled"] += 1
                    continue
                reason = sensor_issue("chla", sample)
                if not reason and i not in keep:
                    reason = "unpaired_oxygen"
                if reason:
                    chla["rejected"].append(dict(index=i, reason=reason))
                else:
                    chla["samples"].append([i, sample[0][0], sample[0][2]])
            chla["accepted"] = len(chla["samples"])
    return dict(**meta, kind="argo_adjusted_oxygen", profile=0, unsampled=unsampled,
                accepted=len(keep), rejected=rejected, levels=list(keep.values()),
                chlorophyll=chla)


def sections(levels, rejected, gap):
    cuts = {entry["index"] for entry in rejected}
    runs = []
    for level in levels:
        new = not runs
        if runs:
            prev = runs[-1][-1]
            dz = level["depth_m"] - prev["depth_m"]
            check(dz > 0, "Non-increasing accepted depths")
            new = dz > gap or any(i in cuts for i in range(prev["index"] + 1, level["index"]))
        if new:
            runs.append([])
        runs[-1].append(level)
    return runs


def sample(row):
    return {k: row[k] for k in ("index", "depth_m", "oxygen_mg_l")}


def endpoints(rows):
    low = min(rows, key=lambda row: row["oxygen_mg_l"])
    return dict(first=sample(rows[0]), last=sample(rows[-1]), minimum=sample(low))


def crossing(a, b, threshold):
    y0, y1 = a["oxygen_mg_l"] - threshold, b["oxygen_mg_l"] - threshold
    return (a["depth_m"] * y1 - b["depth_m"] * y0) / (y1 - y0)


def difference(a, b):
    return None if a is None or b is None else a - b


def structure(rows, threshold, original=None):
    """Use aligned rows for minima and only eligible original pairs for gradients."""
    layers = []
    for low, group in groupby(enumerate(rows), lambda item: item[1]["oxygen_mg_l"] < threshold):
        if not low:
            continue
        indices = [i for i, _ in group]
        start, end = indices[0], indices[-1]
        top = crossing(rows[start - 1], rows[start], threshold) if start else None
        bottom = crossing(rows[end], rows[end + 1], threshold) if end + 1 < len(rows) else None
        layers.append(dict(**endpoints(rows[start:end + 1]), top_m=top, bottom_m=bottom,
                           thickness_m=difference(bottom, top)))
    result = dict(**endpoints(rows), count=len(rows), layers=layers)
    ref = rows if original is None else original
    for name, key, sign in (("thermocline", "ct_c", -1), ("pycnocline", "sigma0_kg_m3", 1)):
        best = None
        for a, b in pairwise(ref):
            z0, z1 = a["depth_m"], b["depth_m"]
            gradient = sign * (b[key] - a[key]) / (z1 - z0)
            if gradient <= 0 or best is not None and gradient <= best["gradient"]:
                continue
            mid = (z0 + z1) / 2
            q = (a["oxygen_mg_l"] + b["oxygen_mg_l"]) / 2
            best = dict(upper_index=a["index"], lower_index=b["index"], top_m=z0,
                        bottom_m=z1, mid_m=mid, gradient=gradient, oxygen_mg_l=q,
                        minimum_offset_m=result["minimum"]["depth_m"] - mid, hypoxic=q < threshold)
        result[name] = best
    return result


def ecology(run, threshold):
    position = max(range(len(run)), key=lambda j: run[j]["mg_m3"])
    peak = run[position]
    z = peak["depth_m"]
    # Integrate by sample-centred support widths, bounded by the outer samples.
    terms = []
    for j, sample_row in enumerate(run):
        a = run[max(0, j - 1)]["depth_m"]
        b = run[min(len(run) - 1, j + 1)]["depth_m"]
        terms.append(sample_row["mg_m3"] * (b - a) / 2)
    summary = structure(run, threshold)
    layers = summary["layers"]
    top = layers[0]["top_m"] if len(layers) == 1 else None
    result = {k: peak[k] for k in ("index", "depth_m", "mg_m3", "error_mg_m3", "oxygen_mg_l",
                                    "ct_c", "sigma0_kg_m3", "hypoxic")}
    result.update(edge=position in (0, len(run) - 1), structure=summary,
                  integral_mg_m2=fsum(terms) if len(run) > 1 else None,
                  hypoxia_top_offset_m=difference(z, top))
    for name in ("thermocline", "pycnocline"):
        result[name + "_offset_m"] = difference(z, (summary[name] or {}).get("mid_m"))
    return result


def oxygen_result(profile, gap, threshold):
    levels = [dict(row, hypoxic=row["oxygen_mg_l"] < threshold) for row in profile["levels"]]
    runs = sections(levels, profile["rejected"], gap)
    coverage = [structure(run, threshold) for run in runs]
    chla = profile["chlorophyll"]
    groups = None
    if chla and chla["mode"] == "D":
        by_index = {row["index"]: row for row in levels}
        pairs = [dict(by_index[i], mg_m3=x, error_mg_m3=e) for i, x, e in chla["samples"]]
        paired_runs = sections(pairs, profile["rejected"] + chla["rejected"], gap)
        groups = [ecology(run, threshold) for run in paired_runs]
    return dict(profile, levels=levels, max_gap_m=gap, threshold_mg_l=threshold,
                coverage=coverage, ecology=groups)


def distance_km(a, b):
    def unit(point):
        lat, lon = radians(point["lat"]), radians(point["lon"])
        return cos(lat) * cos(lon), cos(lat) * sin(lon), sin(lat)

    u, v = unit(a), unit(b)
    cross = [u[i - 1] * v[i] - v[i - 1] * u[i] for i in range(3)]
    return 6371 * atan2(hypot(*cross), fsum(x * y for x, y in zip(u, v, strict=True)))


VALUES = ("oxygen_mg_l", "ct_c", "sigma0_kg_m3")


def interpolate(run, depths, target):
    j = bisect_left(depths, target)
    if depths[j] == target:
        left = right = run[j]
        fraction = 0.0
    else:
        check(j > 0, "Depth outside common span")
        left, right = run[j - 1], run[j]
        fraction = (target - depths[j - 1]) / (depths[j] - depths[j - 1])
    fields = {k: left[k] * (1 - fraction) + right[k] * fraction for k in VALUES}
    return dict(upper=left["index"], lower=right["index"], **fields)


def oxygen_integral(run, lo, hi):
    """Integrate each profile separately on its original clipped intervals."""
    terms = []
    for a, b in pairwise(run):
        z0, z1 = a["depth_m"], b["depth_m"]
        top, base = max(z0, lo), min(z1, hi)
        if base > top:
            midpoint = (top + base) / 2
            q = a["oxygen_mg_l"] + (midpoint - z0) * (b["oxygen_mg_l"] - a["oxygen_mg_l"]) / (z1 - z0)
            terms.append(q * (base - top))
    return fsum(terms)


def span(earlier, later, lo, hi, threshold):
    axes = [[x["depth_m"] for x in run] for run in (earlier, later)]
    grid = sorted(z for z in set(axes[0] + axes[1]) if lo <= z <= hi)
    check(len(grid) >= 2 and grid[0] == lo and grid[-1] == hi, "Bad alignment")
    rows = []
    for z in grid:
        a = interpolate(earlier, axes[0], z)
        b = interpolate(later, axes[1], z)
        rows.append(dict(depth_m=z, earlier=a, later=b, delta_mg_l=b["oxygen_mg_l"] - a["oxygen_mg_l"],
                         delta_ct_c=b["ct_c"] - a["ct_c"],
                         delta_sigma0_kg_m3=b["sigma0_kg_m3"] - a["sigma0_kg_m3"]))
    sides = {}
    for key, run in (("earlier", earlier), ("later", later)):
        aligned = [dict(index=i, depth_m=r["depth_m"], **r[key]) for i, r in enumerate(rows)]
        original = [r for r in run if lo <= r["depth_m"] <= hi]
        sides[key] = structure(aligned, threshold, original)
    a, b = sides["earlier"], sides["later"]
    delta = dict(minimum_mg_l=b["minimum"]["oxygen_mg_l"] - a["minimum"]["oxygen_mg_l"],
                 minimum_depth_m=b["minimum"]["depth_m"] - a["minimum"]["depth_m"],
                 layer_count=len(b["layers"]) - len(a["layers"]))
    for key in ("thermocline", "pycnocline"):
        delta[key + "_m"] = difference((b[key] or {}).get("mid_m"), (a[key] or {}).get("mid_m"))
    for key in ("top_m", "bottom_m", "thickness_m"):
        delta[key] = (difference(b["layers"][0][key], a["layers"][0][key])
                      if len(a["layers"]) == len(b["layers"]) == 1 else None)
    return dict(**sides, rows=rows, delta=delta)


def compare_cycles(a, b, gap, threshold):
    check(a["wmo"] == b["wmo"] and a["direction"] == b["direction"] and
          a["cycle"] < b["cycle"] and a["juld"] < b["juld"], "Incompatible cycle pair")
    spans, widths, integrals = [], [], []
    for earlier in sections(a["levels"], a["rejected"], gap):
        for later in sections(b["levels"], b["rejected"], gap):
            lo = max(earlier[0]["depth_m"], later[0]["depth_m"])
            hi = min(earlier[-1]["depth_m"], later[-1]["depth_m"])
            if hi > lo:
                spans.append(span(earlier, later, lo, hi, threshold))
                widths.append(hi - lo)
                integrals.append(oxygen_integral(later, lo, hi) - oxygen_integral(earlier, lo, hi))
    total = fsum(widths)
    return dict(earlier_cycle=a["cycle"], later_cycle=b["cycle"], days=b["juld"] - a["juld"],
                distance_km=distance_km(a, b), common_m=total, spans=spans,
                mean_delta_mg_l=fsum(integrals) / total if total else None)
