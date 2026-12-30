"""Analytical, integral and statistical references for public command outputs."""
import cmath
import csv
import json
import math
import statistics

G, RHO, R = 9.80665, 1025, 6371000


def dispersion(period, depth):
    """Bracket angular frequency in k. Differentiate it by a complex step."""
    lo, hi = 0.0, 1.0
    while G * hi * math.tanh(hi * depth) < (math.tau / period) ** 2:
        hi *= 2
    for _ in range(80):
        k = (hi + lo) / 2
        if math.sqrt(G * k * math.tanh(k * depth)) < math.tau / period:
            lo = k
        else:
            hi = k
    z = k + 1e-20j
    return math.tau / k, cmath.sqrt(G * z * cmath.tanh(z * depth)).imag / z.imag


def waves(c):
    valid = omitted = 0
    heights = {}
    for period, height in [(10, 0.1), (10, 0.18), (1, 0), (3600, 0.001)]:
        lines = c.text(f"--period={period}", f"--height={height}")
        flux = RHO * G * height**2 * dispersion(period, 200)[1] / 8
        for d, row in zip([200, 100, 50, 20, 10, 5, 2], csv.DictReader(lines), strict=True):
            length, group = dispersion(period, d)
            h = math.sqrt(8 * flux / (RHO * G * group))
            c.equal("depth", float(row.pop("depth_m")), d)
            if h > min(d / 10, length / 20):
                c.equal("linear limit", list(row.values()), ["NA"] * 5)
                omitted += 1
                continue
            valid += 1
            if height == .1:
                heights[d] = float(row["height_m"])
                if d == 200:
                    initial_flux = float(row["flux_W_m"])
            for key, expected in [("height_m", h), ("wavelength_m", length),
                                  ("phase_m_s", length / period), ("group_m_s", group),
                                  ("flux_W_m", flux)]:
                c.near(key, float(row[key]), expected, 2e-10 if key == "wavelength_m" else 2e-11)
            if period == 3600 and d == 2:
                c.near("shallow_phase_m_s", float(row["phase_m_s"]), math.sqrt(G * d), 1e-6)
            if period == 1 and d == 200:
                c.near("deep_group_m_s", float(row["group_m_s"]), G / (2 * math.tau), 1e-12)
    c.text("--period=0", reject=True)
    return dict(valid_depths=valid, omitted_depths=omitted, default_flux_W_m=initial_flux,
                default_heights_m=heights)


def offshore(c):
    default = c.one()
    for depth, wind, share in [(50, 10, .75), (50, 20, .25), (20, 0, 0), (20, 12, 1),
                               (12000, 12, .5)]:
        row = c.one(f"--depth={depth}", f"--wind={wind}", f"--share={share}")
        c.equal("synthetic", row["synthetic"], True)
        c.equal("height", row["hm0_m"], 2)
        # Energy per area = rho*g*(Hm0/4)^2. Each component transports its share.
        energy = RHO * G / 4
        speed = sum(a * dispersion(t, depth)[1] for a, t in [(share, 10), (1-share, 5)])
        c.near("wave_local_W_m", row["wave_local_w_m"], energy * speed, 2e-10)
        c.near("wave_deep_W_m", row["wave_deep_w_m"], energy * G * (5+5*share)/(4*math.pi), 2e-10)
        c.near("wind_W_m2", row["wind_w_m2"], 1.225 * wind**3 / 2, 1e-11)
        if wind == 10:
            c.equal("defaults", row, default)
        if wind == 20:
            c.near("double_speed_ratio", row["wind_w_m2"] / default["wind_w_m2"], 8, 1e-12)
    c.text("--share=1.1", reject=True)
    return dict(default_deep_W_m=default["wave_deep_w_m"], default_local_W_m=default["wave_local_w_m"])


def integral(length, a, b, fn):
    """Composite Simpson quadrature on the physical depth profile."""
    n = 8192
    total = math.fsum((2 + 2 * (i % 2)) * fn(a + (b - a) * i / n) for i in range(1, n))
    return length * (fn(a) + total + fn(b)) / (3 * n)


def coastal(c):
    lines = [[(0, 4000), (300000, 2000), (400000, 200), (450000, 30)]]
    lines += [[(j * (3000 + 250 * i), 80 + (j * (i * 31)) % 420) for j in range(8)]
              for i in range(17)]
    for index, profile in enumerate(lines):
        wind = 12.1 if not index else index - 9
        pressure = 979.8 if not index else 995 + 2 * index
        path = ",".join(f"{x}/{h}" for x, h in profile)
        out = c.text(f"--profile={path}", f"--wind={wind}", f"--pressure={pressure}")
        if not index:
            c.equal("defaults", c.text(), out)
        elapsed = resistance = 0
        x0, h0 = profile[0]
        for (x, h), row in zip(profile, csv.DictReader(out[:-2]), strict=True):
            elapsed += integral(x-x0, h0, h, lambda z: 1 / math.sqrt(G * z))
            resistance += integral(x-x0, h0, h, lambda z: 1 / z)
            c.equal("profile", (float(row["distance_m"]), float(row["depth_m"])), (x, h))
            c.near("speed_m_s", float(row["speed_m_s"]), math.sqrt(G*h), 1e-11)
            c.near("elapsed_s", float(row["elapsed_s"]), elapsed, 1e-8)
            x0, h0 = x, h
        p = (1013.25 - pressure) * 100 / (RHO * G)
        w = 1.225 * .0015 * wind * abs(wind) * resistance / (RHO * G)
        setup, = csv.DictReader(out[-2:])
        for key, val in [("pressure_m", p), ("wind_m", w), ("static_setup_m", p+w)]:
            c.near(key, float(setup[key]), val, 1e-11)
        if not index:
            default = dict(minutes=float(row["elapsed_s"])/60, pressure_m=float(setup["pressure_m"]),
                           wind_m=float(setup["wind_m"]))
    c.text("--profile=0/1,100000/1", "--wind=80", reject=True)
    return dict(profiles=len(lines), segments=sum(len(p)-1 for p in lines), default=default)


def grid(cells, times=(0,), south=-2):
    return "--grid=" + json.dumps(dict(west=178, south=south, dx=1, dy=1, nx=5, ny=5,
                                       periodic=False, times_s=times, cells=cells), separators=(",", ":"))


def currents(c):
    def field(x, y, t):
        return [.25 + x/8 + t*y/28800, -.25 + x*y/32 + t/14400 + x*y*t/115200]

    times = (0, 7200)
    test = grid([field(x, y, t) for t in times for y in range(5) for x in range(5)], times)
    for i in range(8):
        x, y, t = .25 + i/2, .25 + ((3*i+1) % 8)/2, ((5*i+2) % 8)*900 + 450
        lon = x + 178 if x < 2 else x - 182
        head, _ = c.rows(test, f"--lon={lon}", f"--lat={y-2}", f"--time={t}", "--steps=0")
        for value, exact in zip(head["velocity_m_s"], field(x, y, t), strict=True):
            c.near("interpolation_m_s", value, exact, 9e-15)

    # Constant local east and north velocities trace a rhumb line.
    u, v = 1.2, .4
    _, track = c.rows(grid([[u, v]] * 25, south=28), "--lat=30", "--lon=179.99", "--steps=12")
    c.equal("status", track["status"], "complete")
    c.equal("seconds", track["elapsed_s"], 7200)
    phi0 = math.radians(30)
    for i, (lon, lat) in zip(range(13), track["lon_lat"], strict=True):
        phi = phi0 + v*i*600/R
        dlon = (u/v) * (math.asinh(math.tan(phi)) - math.asinh(math.tan(phi0)))
        lam = (179.99 + math.degrees(dlon) + 180) % 360 - 180
        c.near("rhumb_distance_m", R * math.hypot(math.radians(lon-lam) * math.cos(phi),
                                                 math.radians(lat)-phi), 0, .0008)
    c.equal("crossing", track["lon_lat"][-1][0] < 0, True)
    mask = grid([None] + [[0, 0]] * 24)
    head, track = c.rows(mask, "--lon=178.5", "--lat=-1.5")
    c.equal("missing point", (head["velocity_m_s"], track["status"], track["elapsed_s"]),
            (None, "no_data", 0))
    head, _ = c.rows(mask, "--lon=179", "--lat=-1")
    c.equal("zero mask weight", head["velocity_m_s"], [0, 0])
    c.text(grid([[0, 0]] * 24), reject=True)
    return dict(interpolations=8, rhumb_hours=2, grid="synthetic")


def drift(c):
    oil = c.one("--kind=oil")["result"]
    c.equal("oil status", oil["status"], "complete")
    for i, s in zip(range(25), oil["samples"], strict=True):
        c.equal("clock", s["elapsed_s"], i*600)
        a, b, d = s["surface_kg"], s["evaporated_kg"], s["entrained_kg"]
        c.near("mass_closure_kg", a+b+d, 1000, 1.2e-13)
        c.near("log_remaining", math.log(a/1000), -.05*i/6, 1e-14)
        c.near("competing_losses_kg", b, 4*d, 1e-12)
    still = grid([[0, 0]] * 25)
    fixed = c.one(still, "--kind=oil", "--diffusion=0", "--params=1000,0,0,0,0,0")
    c.equal("fixed times", len(fixed["result"]["samples"]), 25)
    for s in fixed["result"]["samples"]:
        c.near("still_lat_deg", s["lon_lat"][1], 0, 1e-12)
        c.equal("no losses", (s["surface_kg"], s["evaporated_kg"], s["entrained_kg"]), (1000, 0, 0))
        c.near("still_lon_deg", s["lon_lat"][0], 179.99, 1e-12)

    for density in (1200, 850, 1025):
        row = c.one(still, "--kind=plastic", f"--params=50,{density},1025,0.001,1,4")
        data = row["result"]
        w, diameter = data["down_m_s"], 50e-6
        weight = (density - RHO) * G * math.pi * diameter**3 / 6
        c.near("force_balance_N", 3*math.pi*.001*diameter*w, weight, 1e-22)
        c.near("Re", data["reynolds"], RHO*abs(w)*diameter/.001, 1e-14)
        c.equal("deposited", data["deposited"], density > RHO)
        last = data["samples"][-1]
        end = 3/w if density > RHO else 14400
        c.equal("plastic status", data["status"], "complete")
        steps = math.ceil(end/600)
        c.near("step_s", data["actual_dt_s"], end/steps, 1e-10)
        for i, sample in zip(range(steps+1), data["samples"], strict=True):
            c.near("elapsed_s", sample["elapsed_s"], i*end/steps, 1e-8)
            c.near("depth_m", sample["depth_m"], max(0, 1+w*i*end/steps), 1e-12)
        c.near("stop_s", last["elapsed_s"], end, 1e-8)
        c.near("stop_depth_m", last["depth_m"], {1200: 4, 850: 0, 1025: 1}[density], 1e-12)
        if density > RHO:
            landing = last["elapsed_s"]
    c.text("--kind=plastic", "--params=5000,1200,1025,0.001,1,4", reject=True)

    # Each member starts at the equator, with only independent random-walk increments.
    ens = c.one(still, "--kind=ensemble", "--params=4096,0,0", "--lon=180", "--lat=0",
                "--steps=24", "--dt=600", "--diffusion=2", "--seed=42")["result"]
    c.equal("completed members", ens["complete"], 4096)
    members = ens["members"]
    c.equal("member count", len(members), 4096)
    east, north, radii = [], [], []
    lon0, lat0 = map(math.radians, ens["spread"]["center"])
    for i, m in enumerate(members):
        c.equal("member", (m["seed"], m["status"], m["elapsed_s"]), (42+i, "complete", 14400))
        lon, lat = map(math.radians, m["endpoint"])
        east.append(R * (lon % math.tau - math.pi))
        north.append(R * lat)
        hav = math.sin((lat-lat0)/2)**2 + math.cos(lat)*math.cos(lat0)*math.sin((lon-lon0)/2)**2
        radii.append(2*R*math.asin(math.sqrt(hav)))
    radii.sort()
    c.near("rms_m", ens["spread"]["rms_m"], math.sqrt(statistics.mean(x*x for x in radii)), 1e-6)
    for p in (50, 90):
        key = f"r{p}_m"
        c.near(key, ens["spread"][key], radii[math.ceil(len(radii)*p/100)-1], 1e-6)
    ratios = {}
    for label, sample in [("east", east), ("north", north)]:
        ratios[label] = statistics.variance(sample)/(2*2*14400)
        c.near(f"{label}_variance_ratio_error", ratios[label], 1, .1)
        c.near(f"{label}_mean_m", statistics.mean(sample), 0, 20)
    # Independent initial-position, constant velocity and diffusion terms.
    field = dict(west=179, south=-1, dx=2, dy=2, nx=2, ny=2, periodic=False,
                 times_s=[0], cells=[[0, 0]] * 4)
    moving = c.one("--grid=" + json.dumps(field, separators=(",", ":")), "--kind=ensemble",
                   "--params=4096,100,0.1", "--lon=180", "--lat=0", "--steps=24", "--dt=600",
                   "--diffusion=2", "--seed=42")["result"]
    c.equal("complete with velocity error", moving["complete"], 4096)
    c.equal("member count with velocity error", len(moving["members"]), 4096)
    expected = 100**2 + (.1*14400)**2 + 2*2*14400
    mixed = {}
    for axis, label in enumerate(("east", "north")):
        displacement = [R * math.radians((m["endpoint"][0] % 360 - 180) if axis == 0
                                         else m["endpoint"][1]) for m in moving["members"]]
        mixed[label] = statistics.pvariance(displacement)/expected
        c.near(label + "_mixed_variance_ratio_error", mixed[label], 1, .1)
    return dict(mixed_population_variance_ratios=mixed, oil_times=len(oil["samples"]),
                bottom_s=landing, members=len(members),
                sample_variance_ratios=ratios)
