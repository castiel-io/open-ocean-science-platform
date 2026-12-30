"""Cross-file pressure pairing and independent pH uncertainty screening."""

from collections import Counter

from bgc_io import check
from bgc_profiles import FILL


def group_for(cast, target, allowed):
    groups = [i for i, modes in enumerate(cast.modes) if target in modes]
    check(len(groups) == 1 and cast.modes[groups[0]][target] in allowed,
          f"Expected one usable {target} group")
    return groups[0]


def unique_by_pressure(pairs):
    lookup = {}
    for pressure, value in pairs:
        check(0 <= pressure <= 10000 and pressure not in lookup, "Missing or duplicate raw pressure")
        lookup[pressure] = value
    return lookup


def direct_samples(sd, core, bio, key):
    """Locate exact raw-pressure matches before checking SD adjusted values."""
    check(sd.modes[0].get(key) == "D", f"Unexpected SD {key} mode")
    group = group_for(bio, key, ("D",))
    raw = bio.series("PRES", group)
    check(raw == core.series("PRES", group), "BD and D group pressures disagree")
    where = unique_by_pressure((p, j) for j, p in enumerate(raw) if p != FILL)
    direct = {}
    for i, p in enumerate(sd.series("PRES")):
        if sd.series(key + "_ADJUSTED_QC")[i] != "1" or sd.series(key + "_dPRES")[i] != 0:
            continue
        check(p in where, f"Unmatched direct {key} sample")
        j = where[p]
        for suffix in ("", "_QC", "_ADJUSTED", "_ADJUSTED_QC", "_ADJUSTED_ERROR"):
            var = key + suffix
            check(sd.series(var)[i] == bio.series(var, group)[j], f"BD vs SD mismatch in {var}")
        check(0 <= sd.series(key + "_ADJUSTED_ERROR")[i] < FILL and
              abs(sd.series(key + "_ADJUSTED")[i]) < FILL, "Invalid direct measurement")
        # Rounded adjusted pressures are not join keys. In these casts a couple
        # of adjusted D values differ from SD by one float32 unit.
        check(core.series("PRES_ADJUSTED_QC", group)[j] == "1" and
              abs(sd.series("PRES_ADJUSTED")[i] - core.series("PRES_ADJUSTED", group)[j]) < 1e-5,
              "Adjusted-pressure disagreement")
        direct[i] = j
    return group, direct, where


def nitrate_result(sd, core, bio, profile):
    check(len({(cast.wmo, cast.cycle, cast.direction) for cast in (sd, core, bio)}) == 1,
          "Cannot pair different floats, cycles or directions")
    # Never condition the minimum on nitrate availability.
    levels = profile["levels"]
    minimum = min(levels, key=lambda item: item["oxygen_mg_l"])
    i = minimum["index"]
    og, oxygen, _ = direct_samples(sd, core, bio, "DOXY")
    ng, nitrate, raw = direct_samples(sd, core, bio, "NITRATE")
    check({item["index"] for item in levels} == oxygen.keys(), "Incomplete oxygen pairing")
    matched = oxygen.keys() & nitrate.keys()
    count = Counter()
    for j in range(sd.nlevels):
        if sd.series("DOXY_ADJUSTED_QC")[j] == sd.series("NITRATE_ADJUSTED_QC")[j] == "1":
            count["both_qc1"] += 1
            count["shifted_oxygen"] += sd.series("DOXY_dPRES")[j] != 0
            count["shifted_nitrate"] += sd.series("NITRATE_dPRES")[j] != 0
    exists = i in matched
    check((sd.series("PRES")[i] in raw) == exists, "Raw nitrate sampling conflicts with SD")
    if exists:
        check(og == ng and oxygen[i] == nitrate[i], "Expected the same sensor group and level")
    else:
        check(sd.series("NITRATE_ADJUSTED")[i] == FILL, "Missing nitrate was filled")
    return dict(accepted=len(levels), both_qc1=count["both_qc1"],
                shifted_nitrate=count["shifted_nitrate"], shifted_oxygen=count["shifted_oxygen"],
                same_pressure=len(matched),
                negative=sum(sd.series("NITRATE_ADJUSTED")[j] < 0 for j in matched),
                at_minimum=exists,
                nitrate_umol_kg=round(sd.series("NITRATE_ADJUSTED")[i], 3) if exists else None)


def screen(errors):
    """Numerical test across unlike quantities. Never reinterpret the pH units."""
    residuals = [abs(value - (1 + oxy / 10)) for value, oxy in errors]
    matched = [o for (_, o), r in zip(errors, residuals, strict=True) if r < 1e-6]
    if len(errors) < 5:
        status = "insufficient"
    elif len(matched) < 5:
        status = "no_pattern"
    elif max(matched) - min(matched) < 0.001:
        status = "insufficient"
    elif len(matched) < len(errors):
        status = "partial_match"
    else:
        status = "suspect_nitrate_formula"
    result = dict(status=status, oxygen_pairs=len(errors), formula_matches=len(matched))
    if errors:
        result["max_abs_residual"] = max(residuals)
    return result


def ph_result(bio):
    g = group_for(bio, "PH_IN_SITU_TOTAL", ("D",))
    mode = bio.modes[g].get("DOXY")
    check(mode in ("A", "D"), "Unexpected oxygen mode")
    ng = group_for(bio, "NITRATE", ("A", "D"))
    nitrate = unique_by_pressure(
        (p, e) for p, e in zip(bio.series("PRES", ng), bio.series("NITRATE_ADJUSTED_ERROR", ng),
                               strict=True) if e != FILL)
    fields = [bio.series(key, g) for key in (
        "PRES", "PH_IN_SITU_TOTAL_ADJUSTED_ERROR", "PH_IN_SITU_TOTAL_ADJUSTED_QC", "DOXY_ADJUSTED_ERROR")]
    entries = [(p, q, flag, o) for p, q, flag, o in zip(*fields, strict=True) if q != FILL]
    reported = unique_by_pressure((p, q) for p, q, _, _ in entries)
    common = reported.keys() & nitrate.keys()
    errors = [(q, o) for _, q, _, o in entries if o != FILL]
    check(all(0 <= e < FILL for e in (*nitrate.values(), *reported.values())) and
          all(0 <= o < FILL for _, o in errors), "Invalid uncertainty")
    return dict(wmo=bio.wmo, cycle=bio.cycle, direction=bio.direction, profile=g, oxygen_mode=mode,
                ph_error_count=len(entries), ph_qc1=sum(flag == "1" for _, _, flag, _ in entries),
                missing_oxygen=len(entries) - len(errors), nitrate_pairs=len(common),
                nitrate_identical=sum(reported[p] == nitrate[p] for p in common), **screen(errors))
