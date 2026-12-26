///|
fn sample(s : @oxygen.Sample) -> Json {
  {
    "index": Json(s.index),
    "depth_m": Json(s.depth_m),
    "oxygen_mg_l": Json(s.oxygen_mg_l),
  }
}

///|
fn boundary(value : Double?) -> Json {
  match value {
    Some(x) => Json(x)
    None => Json::null()
  }
}

///|
fn candidate(value : @oxygen.GradientPeak?) -> Json {
  guard value is Some(v) else { return Json::null() }
  {
    "upper_index": Json(v.upper_index),
    "lower_index": Json(v.lower_index),
    "top_m": Json(v.top_m),
    "bottom_m": Json(v.bottom_m),
    "mid_m": Json(v.mid_m),
    "gradient": Json(v.gradient),
    "minimum_offset_m": Json(v.minimum_offset_m),
    "oxygen_mg_l": Json(v.oxygen_mg_l),
    "hypoxic": Json(v.hypoxic),
  }
}

///|
fn segment(group : @oxygen.Structure) -> Json {
  let c = group.coverage
  let layers : Array[Json] = c.layers.map(l => {
    "first": sample(l.first),
    "last": sample(l.last),
    "minimum": sample(l.minimum),
    "top_m": boundary(l.top_m),
    "bottom_m": boundary(l.bottom_m),
    "thickness_m": boundary(l.thickness_m),
  })
  {
    "first": sample(c.first),
    "last": sample(c.last),
    "minimum": sample(c.minimum),
    "count": Json(c.count),
    "layers": Json(layers),
    "thermocline": candidate(group.thermocline),
    "pycnocline": candidate(group.pycnocline),
  }
}

///|
fn run() -> Unit raise {
  let args = @argparse.Command(
    "bgc",
    about="Screen adjusted oxygen in one delayed-mode Argo S-profile (CDF-1 or CDF-2).",
    flags=[
      @argparse.FlagArg(
        "levels",
        long="levels",
        about="Include paired water samples and oxygen diagnostics",
      ),
    ],
    options=[
      @argparse.OptionArg(
        "atlas",
        long="atlas",
        about="Required GSW-C atlas directory",
      ),
      @argparse.OptionArg(
        "threshold",
        long="threshold",
        about="Strict oxygen threshold in mg/L",
        default_values=["2"],
      ),
      @argparse.OptionArg(
        "gap",
        long="gap",
        about="Maximum interval in metres between oxygen samples",
        default_values=["60"],
      ),
    ],
    positionals=[@argparse.PositionArg("file", about="Local SD profile file")],
  ).parse()
  guard args.values.get("atlas") is Some([dir]) &&
    args.values.get("file") is Some([path]) else {
    fail("Expected --atlas and one local S-profile file.")
  }
  let threshold_mg_l = @string.parse_double(args.values["threshold"][0])
  let max_gap_m = @string.parse_double(args.values["gap"][0])
  guard threshold_mg_l > 0 &&
    threshold_mg_l <= 20 &&
    max_gap_m > 0 &&
    !max_gap_m.is_inf() else {
    fail("Expected threshold in (0,20] and a positive finite gap.")
  }
  let p = @argo.read_oxygen(@localfile.read_file(path))
  let atlas = @localatlas.read_atlas(dir)
  let samples : Array[@oxygen.PairedSample?] = []
  let rows : Array[Json] = []
  let mut rejected = 0
  for level in p.levels {
    let w = level.water
    while rejected < p.rejected.length() && p.rejected[rejected].index < w.index {
      samples.push(None)
      rejected += 1
    }
    guard atlas.salinity(w.sp, w.p_dbar, p.lon, p.lat) is Some(sa) &&
      @seawater.depth_m(w.p_dbar, p.lat) is Some(depth) &&
      @oxygen.paired_level(
        w.sp,
        sa,
        w.t90_c,
        w.p_dbar,
        MicromolesPerKg(level.doxy_umol_kg),
        threshold_mg_l~,
      )
      is Some(pair) else {
      fail("Cannot convert water sample at level " + w.index.to_string())
    }
    let d = pair.diagnostic
    samples.push(
      Some({
        sample: { index: w.index, depth_m: depth, oxygen_mg_l: d.oxygen_mg_l, },
        ct_c: pair.ct_c,
        sigma0_kg_m3: pair.sigma0_kg_m3,
      }),
    )
    if args.flags.get("levels") == Some(true) {
      rows.push({
        "index": Json(w.index),
        "depth_m": Json(depth),
        "p_dbar": Json(w.p_dbar),
        "t90_c": Json(w.t90_c),
        "sp": Json(w.sp),
        "sa_g_kg": Json(sa),
        "ct_c": Json(pair.ct_c),
        "sigma0_kg_m3": Json(pair.sigma0_kg_m3),
        "temp_qc": Json(level.temp_qc),
        "psal_qc": Json(level.psal_qc),
        "oxygen_umol_kg": Json(level.doxy_umol_kg),
        "oxygen_error_umol_kg": Json(level.doxy_error_umol_kg),
        "density_kg_m3": Json(d.density_kg_m3),
        "oxygen_mg_l": Json(d.oxygen_mg_l),
        "saturation_pct": Json(d.saturation_pct),
        "aou_umol_kg": Json(d.aou_umol_kg),
        "hypoxic": Json(d.hypoxic),
      })
    }
  }
  guard @oxygen.structure(samples, threshold_mg_l~, max_gap_m~)
    is Some(coverage) else {
    fail("Invalid paired sample or depth sequence.")
  }
  let excluded : Array[Json] = p.rejected.map(r => {
    "index": Json(r.index),
    "reason": Json(r.reason),
  })
  let result : Json = {
    "kind": "argo_adjusted_oxygen",
    "wmo": Json(p.wmo),
    "cycle": Json(p.cycle),
    "profile": 0,
    "direction": Json(p.direction),
    "lat": Json(p.lat),
    "lon": Json(p.lon),
    "juld": Json(p.juld),
    "time_qc": Json(p.time_qc),
    "slots": Json(p.slots),
    "unsampled": Json(p.unsampled),
    "accepted": Json(p.levels.length()),
    "rejected": Json(excluded),
    "threshold_mg_l": Json(threshold_mg_l),
    "max_gap_m": Json(max_gap_m),
    "coverage": Json(coverage.map(segment)),
    "levels": Json(rows),
  }
  println(result.stringify())
}

///|
fn main {
  run() catch {
    Failure(s) | @pipeline.Invalid(s) => @localfile.diagnostic(s)
    _ => @localfile.diagnostic("Invalid input or arguments. See --help.")
  }
}
