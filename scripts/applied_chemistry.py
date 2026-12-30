"""Published GSW examples, optional GSW-C, and a decimal carbonate reference."""
import csv
from decimal import Decimal as D, localcontext
from hashlib import sha256
import itertools
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

from verify_science import PINS, fetch

ROOT = Path(__file__).resolve().parents[1]
CASTS = {
    "5900400": "bfc84a31ffa19365c9cd3f5b43eac786c2074926af8ae29eb5e4f44646fb0fb6",
    "6902746": "24139c11d7ff0059dd75fac1f36cb86d3042eaca28a1a3bfbbb6eef010278563",
}
# TEOS-10 gsw_O2sol_SP_pt example, version 3.05. Columns SP, pt0 and umol/kg.
EXAMPLE = [(34.7118, 28.8099, 194.6825431692940), (34.8915, 28.4392, 195.6135062814438),
           (35.0256, 22.7862, 214.6559360234014), (34.8472, 10.2262, 273.5652832698713),
           (34.7366, 6.8272, 295.1580761415903), (34.7324, 4.3236, 312.9598716631408)]

REFERENCE = r"""
#include <stdio.h>
#include "gswteos-10.h"
int main(void) {
    double sp, sa, t, p;
    int n;
    while ((n = scanf("%lf%lf%lf%lf", &sp, &sa, &t, &p)) == 4) {
        const double pt = p < 0 ? t : gsw_pt0_from_t(sa,t,p);
        const double rho = p < 0 ? 1025 : gsw_rho(sa,gsw_ct_from_t(sa,t,p),p);
        printf("%.17g %.17g %.17g\n", pt,rho,gsw_o2sol_sp_pt(sp,pt));
    }
    return n == EOF && !ferror(stdin) ? 0 : 1;
}
"""


def gsw(c, samples):
    cache = c.args.gsw_cache.resolve()
    cache.mkdir(exist_ok=True, parents=True)
    with TemporaryDirectory(dir=cache) as folder:
        work = Path(folder)
        for name in ("LICENSE", "gsw_internal_const.h", "gswteos-10.h", "gsw_saar_data.h",
                     "gsw_oceanographic_toolbox.c", "gsw_saar.c"):
            file = cache / name
            if not file.exists() and c.args.download:
                data = fetch(name, PINS[name])
                with file.open("xb") as f:
                    f.write(data)
            if not file.is_file() or file.stat().st_size > 10485760:
                raise ValueError(f"missing or oversized {name} in --gsw-cache")
            data = file.read_bytes()
            c.equal(name, sha256(data).hexdigest(), PINS[name])
            (work / name).write_bytes(data)
        (work / "o2.c").write_text(REFERENCE, encoding="ascii")
        sources = ["o2.c", "gsw_oceanographic_toolbox.c", "gsw_saar.c"]
        if sys.platform == "win32":
            flags = ["cl", "/nologo", "/O2", "/fp:precise", "/TP", "/EHsc",
                     "/D_CRT_SECURE_NO_WARNINGS", *sources, "/Fe:o2.exe"]
        else:
            flags = ["cc", "-O2", "-ffp-contract=off", *sources, "-lm", "-o", "o2"]
        subprocess.run(flags, cwd=work, stdout=sys.stderr, check=True, timeout=120)
        text = "".join(" ".join(map(str, row)) + "\n" for row in samples)
        exe = work / ("o2.exe" if sys.platform == "win32" else "o2")
        output = subprocess.check_output([exe], input=text, encoding="ascii", cwd=work, timeout=30)
        return [list(map(float, row.split())) for row in output.splitlines()]


def oxygen(c):
    for i, (sp, pt, ref) in enumerate(EXAMPLE):
        mg = [0, 1.99, 2, 2.01, 4, 12][i]
        row = c.one(f"--water={sp},{pt},1025", "--unit=mg/L", f"--oxygen={mg}")
        obs = mg * 1000 / (1025 * .0319988)
        c.near("example_equilibrium_umol_kg", row["equilibrium_umol_kg"], ref, 1e-12)
        c.near("volume_to_mass_umol_kg", row["oxygen_umol_kg"], obs, 2e-13)
        c.near("saturation_pct", row["saturation_pct"], 100 * obs / ref, 1e-12)
        c.near("example_aou_umol_kg", row["aou_umol_kg"], ref - obs, 1e-12)
        c.equal("threshold", row["hypoxic"], mg < 2)
    c.text("--water=35,15,1025", reject=True)
    c.text("--water=41,15,1025", "--oxygen=10", reject=True)
    if not c.args.gsw_cache:
        return dict(published_examples=len(EXAMPLE), gsw_c="skipped (no --gsw-cache)")

    # The negative pressure sentinel is private to the reference process.
    grid = [(40*i/12, 0, -2+3.5*j, -1) for i, j in itertools.product(range(13), repeat=2)]
    sp_values = [0, 5, 10, 15, 20, 25, 30, 32, 34, 35, 36, 38, 40]
    temperatures = [-2, -1, 0, 1, 3, 6, 10, 15, 20, 25, 30, 35, 40]
    fixed = [(sp, 0, theta, -1) for sp, theta in itertools.product(sp_values, temperatures)]
    levels, mg_values = [], []
    for wmo, digest in CASTS.items():
        text = (ROOT / "docs" / f"argo-{wmo}.csv").read_text(encoding="utf-8")
        c.equal(wmo, sha256(text.encode()).hexdigest(), digest)
        for index, row in enumerate(csv.DictReader(text.splitlines())):
            mg_values.append([0, 1.8, 2, 2.2, 8, 15][index % 6])
            levels.append(tuple(float(row[k]) for k in ("SP", "SA_g_kg", "t90_C", "p_dbar")))
    c.equal("cast levels", len(levels), 164)
    samples = grid + levels + fixed
    peak_error = -1
    for i, (sample, expected) in enumerate(zip(samples, gsw(c, samples), strict=True)):
        sp, sa, t, p = sample
        pt, rho, ref = expected
        water = f"--water={sp},{t},1025" if p < 0 else f"--level={sp},{sa},{t},{p}"
        original = i >= len(grid) + len(levels)
        obs = 150 if original else (53 * i) % 401
        row = c.one(water, f"--oxygen={obs}")
        c.near("pt0_C", row["pt0_c"], pt, 2e-12)
        c.near("rho_kg_m3", row["density_kg_m3"], rho, 5e-11)
        c.near("mass_to_volume_mg_L", row["oxygen_mg_l"], .0319988 * obs * rho/1000, 1e-12)
        label = "specified" if original else "grid" if p < 0 else "level"
        if p >= 0:
            mg = mg_values[i-len(grid)]
            converted = c.one(water, "--unit=mg/L", f"--oxygen={mg}")
            measured = mg * 1000 / (.0319988 * rho)
            c.equal("level strict hypoxia", converted["hypoxic"], mg < 2)
            c.near("level_mg_to_mass", converted["oxygen_umol_kg"], measured, 2e-12)
            c.near("level_mg_aou", converted["aou_umol_kg"], ref - measured, 2e-12)
            c.near("level_saturation_pct", converted["saturation_pct"], 100 * measured/ref, 2e-12)
        if label == "grid" and abs(row["equilibrium_umol_kg"]-ref) > peak_error:
            peak_error = abs(row["equilibrium_umol_kg"]-ref)
            peak_input = dict(sp=sp, pt0_C=t, gsw_c=ref, cli=row["equilibrium_umol_kg"])
        c.near(label + "_equilibrium_umol_kg", row["equilibrium_umol_kg"], ref, 1e-12)
        c.near(label + "_aou_umol_kg", row["aou_umol_kg"], ref-obs, 1e-12)
    return dict(published_examples=len(EXAMPLE), gsw_c="pass", grid=len(grid),
                specified_grid=len(fixed), levels=len(levels), largest_grid_difference=peak_input)


def polynomial(x, *a):
    return D(a[0]) + sum(D(v) * x**i for i, v in enumerate(a[1:], 1))


def seawater(sp, temp):
    """Dickson et al. ch. 5, table 2, eqs. 25–30, 37, 40, 43, 46, 62. Mucci for Ksp."""
    s, t = D(sp), D(temp) + D("273.15")
    root, log_t = s.sqrt(), t.ln()
    chlorinity = s / D("1.80655")
    boron, fluoride, calcium = (chlorinity * D(a) / D(m) for a, m in
                                [(".000232", "10.811"), (".000067", "18.9984"), (".02127", "40.078")])
    k1 = D(10)**(polynomial(s, "61.2172", ".011555", "-.0001152") -
                 D("3633.86") / t - D("9.67770") * log_t)
    k2 = D(10)**(polynomial(s, "-25.929", ".01781", "-.0001122") -
                 D("471.78") / t + D("3.16967") * log_t)
    kb = (polynomial(root, "148.0248", "137.1942", "1.62142")
          + polynomial(root, "-8966.90", "-2890.53", "-77.942", "1.728", "-.0996") / t
          - polynomial(root, "24.4344", "25.085", ".2474") * log_t + D(".053105") * t * root).exp()
    kw = (polynomial(root, "148.9652", "-5.977", "-.01615")
          + polynomial(root, "-13847.26", "118.67") / t
          + polynomial(root, "-23.6521", "1.0495") * log_t).exp()
    kf = (polynomial(root, "-9.68", ".111") + 874/t).exp()
    k0 = (D("9345.17")/t + D("23.3585")*(t/100).ln() - D("60.2409")
          + s*polynomial(t, ".023517", "-.00023656", "4.7036e-7")).exp()
    phi = (polynomial(t, "-1521.35", "11.8048", "-.0327957", ".0000316528")
           / (t*D("82.05737"))).exp()
    ksp = D(10)**(polynomial(root, "-171.945", "-.068393", "-.10018", ".0059415")
                  + t * polynomial(root, "-.077993", ".0017276")
                  + polynomial(root, "2903.293", "88.135")/t + D("71.595")*t.log10())
    return k1, k2, kb, kw, kf, k0, phi, ksp, boron, fluoride, calcium


def equilibrium(constants, alkalinity, total):
    """Newton iteration in x = [CO3]/[HCO3]. All balance terms here are mol/kg."""
    k1, k2, kb, kw, kf, k0, phi, ksp, boron, fluoride, calcium = constants
    q, b, f = k2 / k1, k2 / kb, kf / k2
    ct, ta = D(total)/10**6, D(alkalinity)/10**6
    x = k2 * 10**8
    for _ in range(40):
        norm = 1 + x + q/x
        balance = (ct*(1+2*x)/norm + boron*x/(x+b) + kw*x/k2 - k2/x
                   - fluoride/(1+f*x) - ta)
        if abs(balance) < D("1e-43"):
            break
        slope = (ct*(1 + 4*q/x + q/x**2)/norm**2 + boron*b/(x+b)**2 + kw/k2
                 + k2/x**2 + fluoride*f/(1+f*x)**2)
        x -= min(x/2, balance/slope)
    else:
        raise ValueError("reference equilibrium failed to converge")
    hco3 = total / norm
    co2, co3 = hco3*q/x, hco3*x
    return dict(ph_total=(x/k2).log10(), co2_star_umol_kg=co2, bicarbonate_umol_kg=hco3,
                carbonate_umol_kg=co3, fco2_uatm=co2/k0, pco2_uatm=co2/(k0*phi),
                omega_aragonite=co3*calcium/(10**6*ksp))


def carbonate(c):
    with localcontext() as ctx:
        ctx.prec = 50
        count = 0
        for sp, t in itertools.product((20, 35, 40), (9, 25, 33)):
            constants = seawater(sp, t)
            for dic in range(1750, 2251, 50):
                ta = dic + 300
                row = c.one(f"--sp={sp}", f"--temp={t}", f"--ta={ta}", f"--dic={dic}", "--add=100")
                if (sp, t, dic) == (35, 25, 2000):
                    c.equal("default", row, c.one())
                for stage, total in [("before", dic), ("after", dic+100)]:
                    r = row[stage]
                    c.equal("DIC", r["dic_umol_kg"], total)
                    for key, value in equilibrium(constants, ta, total).items():
                        bound = {"ph_total": 1e-13, "omega_aragonite": 6e-13,
                                 "pco2_uatm": 2e-10, "fco2_uatm": 2e-10}.get(key, 6e-11)
                        c.near(key, r[key], float(value), bound)
                    c.near("carbon_sum_umol_kg", r["bicarbonate_umol_kg"] +
                           r["carbonate_umol_kg"] + r["co2_star_umol_kg"], total, 2e-12)
                    c.near("TA_residual_umol_kg", r["alkalinity_residual_umol_kg"], 0, 1e-8)
                c.equal("pH falls", row["after"]["ph_total"] < row["before"]["ph_total"], True)
                for prop in ("ph_total", "pco2_uatm", "carbonate_umol_kg", "omega_aragonite"):
                    key = "delta_ph" if prop == "ph_total" else "delta_"+prop
                    c.near(key, row[key], row["after"][prop]-row["before"][prop], 1e-12)
                pct = 100 * (10**(-row["delta_ph"])-1)
                c.near("hydrogen_change_pct", row["hydrogen_change_pct"], pct, 1e-12)
                count += 1
    zero = c.one("--add=0")
    c.equal("no addition", zero["before"], zero["after"])
    c.text("--ta=500", "--dic=3400", reject=True)
    return dict(new_scenarios=count, states=2*count, decimal_precision=50)
