"""Independent PAR fit, threshold and peak calculations for the pinned casts."""

from itertools import pairwise
from math import exp, fsum, log

from bgc_io import check
from bgc_profiles import FILL, absent, adjusted, channel, difference, observed, reference


def optical_channel(cast, name):
    accepted, rejected, unsampled = [], [], 0
    broken = False
    for i, (pressure, item) in enumerate(zip(adjusted(cast, "PRES"), channel(cast, name), strict=True)):
        if absent(item):
            unsampled += 1
            continue
        (value, qc, error), dp, _, _ = item
        p, flag, pe = pressure
        if qc == "8":
            reason = "interpolated"
        elif flag != "1" or qc != "1":
            reason = "qc"
        elif not (0 <= p <= 10000 and 0 <= pe < FILL and 0 <= error < FILL):
            raise ValueError("Unexpected pressure or uncertainty in pinned optical inputs")
        elif abs(dp) > 0.5:
            reason = "displacement"
        elif not 0 <= value < FILL:
            reason = "value"
        elif name == "DOWNWELLING_PAR" and value <= error:
            reason = "below_error"
        else:
            accepted.append([i, p, value, error, dp, int(broken)])
            broken = False
            continue
        rejected.append(dict(index=i, reason=reason))
        broken = broken or reason != "interpolated"
    return dict(samples=accepted, rejected=rejected, unsampled=unsampled)


def optical_profile(cast, exe):
    result = observed(cast, "PRES", "DOWNWELLING_PAR", "CHLA")
    result.update(par=optical_channel(cast, "DOWNWELLING_PAR"),
                  chla=optical_channel(cast, "CHLA"), chla_mode=cast.modes[0]["CHLA"])
    curves = {}
    for key in ("par", "chla"):
        samples = result[key]["samples"]
        depths = reference(exe, [(row[1], result["lat"]) for row in samples])
        curves[key] = [(d[0], row[2], bool(row[5])) for d, row in zip(depths, samples, strict=True)]
    return result, curves


def split_curve(curve, gap):
    out = []
    for z, x, broken in curve:
        check(not out or z > out[-1][0], "Non-increasing optical depth")
        out.append([z, x, bool(out) and (broken or z - out[-1][0] > gap)])
    return out


def light_at(par, z):
    for depth, value, _ in par:
        if depth == z:
            return value
    for (a, x, _), (b, y, gap) in pairwise(par):
        if a < z < b and not gap:
            return exp(((b - z) * log(x) + (z - a) * log(y)) / (b - a))
    return None


def fit_surface(analysis):
    par, window = analysis["par"], analysis["fit_m"]
    end = next((i for i, (_, _, cut) in enumerate(par) if cut), len(par))
    upper = [(z, log(q)) for z, q, _ in par[:end] if z <= window]
    n = analysis["fit_count"] = len(upper)
    if not par or n == 0:
        return "coverage"
    if par[0][0] > 2:
        return "deep_start"
    if n < 5 or upper[-1][0] - upper[0][0] < window / 2:
        return "coverage"
    zbar, ybar = (fsum(column) / n for column in zip(*upper))
    xx = fsum((z - zbar) ** 2 for z, _ in upper)
    xy = fsum((z - zbar) * (q - ybar) for z, q in upper)
    yy = fsum((q - ybar) ** 2 for _, q in upper)
    check(xx > 0 and yy > 0 and xy < 0, "Expected an attenuating fit in these cases")
    slope = xy / xx
    analysis["r2"] = xy ** 2 / (xx * yy)
    if analysis["r2"] < 0.8:
        return "scatter"
    surface = exp(ybar - slope * zbar)
    check(20 <= surface < FILL and par[0][1] > surface / 100, "Unexpected surface PAR range")
    analysis.update(surface=surface, upper_kd=-slope)
    for j in range(1, end):
        if par[j][1] <= surface / 100:
            a, x, _ = par[j - 1]
            b, y, _ = par[j]
            depth = a + log(0.01 * surface / x) * (b - a) / log(y / x)
            analysis.update(bracket=j, one_percent_m=depth, mean_kd=log(100) / depth)
            return "ok"
    check(end < len(par), "Unexpected uncrossed complete profile")
    return "gap"


def light_result(profile, fit, gap):
    source, curves = profile
    par, chla = (split_curve(curves[key], gap) for key in ("par", "chla"))
    result = dict(fit_m=fit, gap_m=gap, par=par, chla=chla, r2=None, surface=None, upper_kd=None,
                  one_percent_m=None, mean_kd=None, bracket=None, peak=None, edge=False,
                  peak_par=None, peak_percent=None, offset_m=None)
    result["status"] = fit_surface(result)
    if chla:
        peak = max(range(len(chla)), key=lambda j: chla[j][1])
        z, _, cut = chla[peak]
        edge = peak == 0 or peak == len(chla) - 1 or cut or chla[peak + 1][2]
        q = light_at(par, z)
        result.update(peak=peak, edge=edge, peak_par=q, offset_m=difference(z, result["one_percent_m"]))
        if q is not None and result["surface"] is not None:
            result["peak_percent"] = 100 * q / result["surface"]
    return dict(source=source, analysis=result)
