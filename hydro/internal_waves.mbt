///|
priv struct WaveRequest {
  top_m : Double
  bottom_m : Double
  count : Int32
}

///|
fn wave_settings(text : String) -> WaveRequest raise {
  guard values(text, 3) is [top_m, bottom_m, n] &&
    top_m >= 0 &&
    bottom_m > top_m &&
    bottom_m <= 12000 &&
    n >= 1 &&
    n <= 8 &&
    n.floor() == n else {
    raise @pipeline.Invalid("Expected top_m,bottom_m and 1..8 vertical modes.")
  }
  { top_m, bottom_m, count: n.to_int(), }
}

///|
/// Restrict the model to the requested slab. No extrapolation, smoothing,
/// gap filling or replacement of nonpositive N² with a stability floor.
fn wave_column(
  p : @argo.Profile,
  cast : @changes.Cast?,
  w : WaveRequest,
) -> (String, Array[@modes.Layer]) {
  guard cast is Some(c) else { return ("no_data", []) }
  let samples = c.section.readings().to_array()
  let layers : Array[@modes.Layer] = []
  guard samples.length() >= 2 &&
    samples.length() == p.levels.length() &&
    samples[0].depth_m <= w.top_m &&
    samples[samples.length() - 1].depth_m >= w.bottom_m else {
    return ("outside", [])
  }
  fn parcel(i : Int32) -> @seawater.Parcel {
    let r = samples[i]
    {
      level: r.level,
      p_dbar: p.levels[i].p_dbar,
      sa_g_kg: r.values.sa_g_kg,
      ct_c: r.values.ct_c,
    }
  }
  for i in 1..<samples.length() {
    let a = samples[i - 1]
    let b = samples[i]
    if b.depth_m <= w.top_m || a.depth_m >= w.bottom_m {
      continue
    }
    guard b.level == a.level + 1 && b.depth_m - a.depth_m <= 100 else {
      return ("gap", [])
    }
    guard @seawater.buoyancy(parcel(i - 1), parcel(i), p.lat) is Some(v) else {
      return ("invalid_layer", [])
    }
    guard v.n2 > 0 else { return ("nonpositive_n2", []) }
    layers.push({
      top_m: a.depth_m.max(w.top_m),
      bottom_m: b.depth_m.min(w.bottom_m),
      n2: v.n2,
    })
  }
  ("ok", layers)
}

///|
fn wave_row(
  p : @argo.Profile,
  cast : @changes.Cast?,
  w : WaveRequest,
  lengths~ : Array[Double] = [],
) -> Json {
  let (reason, layers) = wave_column(p, cast, w)
  let result = @modes.solve(layers, p.lat, w.count)
  let status = if reason == "ok" && result is None {
    "unresolved"
  } else {
    reason
  }
  let modes : Array[Json] = []
  let mut high = None
  if result is Some(s) {
    if s.min_n_rad_s > s.coriolis_s_inv.abs() {
      high = Some(s.min_n_rad_s)
    }
    for mode in s.modes {
      let fields : Map[String, Json] = {
        "order": Json(mode.order),
        "speed_m_s": Json(mode.speed_m_s),
        "displacement": Json(mode.displacement),
      }
      if !lengths.is_empty() {
        fields["dispersion"] = Json::array(
          lengths.map(km => {
            dispersion(
              km,
              w.bottom_m - w.top_m,
              mode.speed_m_s,
              s.coriolis_s_inv,
              s.min_n_rad_s,
            )
          }),
        )
      }
      modes.push(Json::object(fields))
    }
  }
  {
    "kind": "internal_waves",
    "wmo": Json(p.wmo),
    "cycle": Json(p.cycle),
    "profile": Json(p.index),
    "latitude": if p.position_qc == 1 && p.lat.abs() <= 90 {
      Json(p.lat)
    } else {
      Json::null()
    },
    "top_m": Json(w.top_m),
    "bottom_m": Json(w.bottom_m),
    "step_m": Json((w.bottom_m - w.top_m) / 64),
    "status": Json(status),
    "layers": Json(layers.length()),
    "abs_f_rad_s": number(result.map(x => x.coriolis_s_inv.abs())),
    "min_n_rad_s": number(result.map(x => x.min_n_rad_s)),
    "max_n_rad_s": number(result.map(x => x.max_n_rad_s)),
    "common_lower_rad_s": number(
      if high is Some(_) {
        result.map(x => x.coriolis_s_inv.abs())
      } else {
        None
      },
    ),
    "common_upper_rad_s": number(high),
    "modes": Json::array(modes),
  }
}
