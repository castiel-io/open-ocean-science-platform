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
fn estimate_json(p : @oxygen.Estimate) -> Json {
  {
    "upper": Json(p.upper),
    "lower": Json(p.lower),
    "oxygen_mg_l": Json(p.oxygen_mg_l),
    "ct_c": Json(p.ct_c),
    "sigma0_kg_m3": Json(p.sigma0_kg_m3),
  }
}

///|
fn depth_change(a : Double?, b : Double?) -> Json {
  guard a is Some(x) && b is Some(y) else { return Json::null() }
  Json(y - x)
}

///|
fn change_report(c : @oxygen.Changes, levels : Bool) -> Json {
  let spans : Array[Json] = c.spans.map(s => {
    let rows : Array[Json] = if levels {
      s.rows.map(r => {
        "depth_m": Json(r.depth_m),
        "earlier": estimate_json(r.earlier),
        "later": estimate_json(r.later),
        "delta_mg_l": Json(r.later.oxygen_mg_l - r.earlier.oxygen_mg_l),
        "delta_ct_c": Json(r.later.ct_c - r.earlier.ct_c),
        "delta_sigma0_kg_m3": Json(
          r.later.sigma0_kg_m3 - r.earlier.sigma0_kg_m3,
        ),
      })
    } else {
      []
    }
    let x = s.earlier.coverage
    let y = s.later.coverage
    let one = if x.layers.length() == 1 { Some(x.layers[0]) } else { None }
    let two = if y.layers.length() == 1 { Some(y.layers[0]) } else { None }
    let delta : Json = {
      "minimum_mg_l": Json(y.minimum.oxygen_mg_l - x.minimum.oxygen_mg_l),
      "minimum_depth_m": Json(y.minimum.depth_m - x.minimum.depth_m),
      "thermocline_m": depth_change(
        s.earlier.thermocline.map(p => p.mid_m),
        s.later.thermocline.map(p => p.mid_m),
      ),
      "pycnocline_m": depth_change(
        s.earlier.pycnocline.map(p => p.mid_m),
        s.later.pycnocline.map(p => p.mid_m),
      ),
      "layer_count": Json(y.layers.length() - x.layers.length()),
      "top_m": depth_change(one.bind(p => p.top_m), two.bind(p => p.top_m)),
      "bottom_m": depth_change(
        one.bind(p => p.bottom_m),
        two.bind(p => p.bottom_m),
      ),
      "thickness_m": depth_change(
        one.bind(p => p.thickness_m),
        two.bind(p => p.thickness_m),
      ),
    }
    let item : Json = {
      "earlier": segment(s.earlier),
      "later": segment(s.later),
      "delta": delta,
      "rows": Json(rows),
    }
    item
  })
  {
    "earlier_cycle": Json(c.earlier_cycle),
    "later_cycle": Json(c.later_cycle),
    "days": Json(c.days),
    "distance_km": Json(c.distance_km),
    "common_m": Json(c.common_m),
    "mean_delta_mg_l": boundary(c.mean_delta_mg_l),
    "spans": Json(spans),
  }
}

///|
fn ecology_report(
  samples : Array[@oxygen.PairedSample?],
  rows : Array[Array[Double]],
  rejected : Array[Int32],
  threshold_mg_l : Double,
  max_gap_m : Double,
) -> Json {
  let pigments : Array[@oxygen.Pigment] = rows.map(r => {
    index: r[0].to_int(),
    mg_m3: r[1],
    error_mg_m3: r[2],
  })
  guard @oxygen.ecology(
      samples,
      pigments,
      rejected,
      threshold_mg_l~,
      max_gap_m~,
    )
    is Some(spans) else {
    return Json::null()
  }
  let out : Array[Json] = []
  for span in spans {
    let s = span.structure
    let peak = span.peak
    let p = peak.sample
    let top = match s.coverage.layers {
      [layer] => layer.top_m
      _ => None
    }
    out.push({
      "structure": segment(s),
      "index": Json(p.index),
      "depth_m": Json(p.depth_m),
      "mg_m3": Json(span.pigment.mg_m3),
      "error_mg_m3": Json(span.pigment.error_mg_m3),
      "edge": Json(span.edge),
      "oxygen_mg_l": Json(p.oxygen_mg_l),
      "ct_c": Json(peak.ct_c),
      "sigma0_kg_m3": Json(peak.sigma0_kg_m3),
      "hypoxic": Json(p.oxygen_mg_l < threshold_mg_l),
      "integral_mg_m2": boundary(span.integral_mg_m2),
      "thermocline_offset_m": boundary(
        s.thermocline.map(g => p.depth_m - g.mid_m),
      ),
      "pycnocline_offset_m": boundary(
        s.pycnocline.map(g => p.depth_m - g.mid_m),
      ),
      "hypoxia_top_offset_m": boundary(top.map(z => p.depth_m - z)),
    })
  }
  Json(out)
}

///|
fn read_cast(
  path : String,
  atlas : @salinity.Atlas,
  threshold_mg_l : Double,
  max_gap_m : Double,
  levels : Bool,
) -> (@oxygen.Cast, Json) raise {
  let p = @argo.read_oxygen(@localfile.read_file(path))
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
    if levels {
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
    "chlorophyll": match p.chlorophyll {
      Some(c) => c.report(levels~)
      None => Json::null()
    },
    "ecology": match p.chlorophyll {
      Some(c) if c.mode == "D" =>
        ecology_report(
          samples,
          c.rows(),
          c.rejected.map(r => r.index),
          threshold_mg_l,
          max_gap_m,
        )
      _ => Json::null()
    },
    "levels": Json(rows),
  }
  let cast : @oxygen.Cast = {
    wmo: p.wmo,
    cycle: p.cycle,
    direction: p.direction,
    juld: p.juld,
    lat: p.lat,
    lon: p.lon,
    samples,
  }
  (cast, result)
}

///|
fn run() -> Unit raise {
  let args = @argparse.Command(
    "bgc",
    about="Screen adjusted oxygen and co-located chlorophyll in one or two delayed-mode Argo S-profiles (CDF-1 or CDF-2).",
    flags=[
      @argparse.FlagArg(
        "levels",
        long="levels",
        about="Include paired water samples and oxygen diagnostics",
      ),
    ],
    options=[
      @argparse.OptionArg(
        "compare",
        long="compare",
        about="Another cycle of the same float and direction",
      ),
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
  let atlas = @localatlas.read_atlas(dir)
  let levels = args.flags.get("levels") == Some(true)
  let (a, one) = read_cast(path, atlas, threshold_mg_l, max_gap_m, levels)
  guard args.values.get("compare") is Some([other]) else {
    println(one.stringify())
    return
  }
  let (b, two) = read_cast(other, atlas, threshold_mg_l, max_gap_m, levels)
  guard @oxygen.compare_cycles(a, b, threshold_mg_l~, max_gap_m~) is Some(c) else {
    fail("Expected distinct chronological cycles of one float and direction.")
  }
  let result : Json = {
    "kind": "argo_oxygen_cycles",
    "earlier": if a.cycle < b.cycle {
      one
    } else {
      two
    },
    "later": if a.cycle < b.cycle {
      two
    } else {
      one
    },
    "comparison": change_report(c, levels),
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
