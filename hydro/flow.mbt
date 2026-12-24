///|
/// Hydrographic inputs at the observed pressure levels. Positions are east
/// and north positive. The integral interpolates specific volume anomaly
/// in sea pressure and does not substitute depth for pressure.
priv struct Knot {
  level : Int32
  p : Double
  depth : Double
  anomaly : Double
}

///|
priv struct Station {
  sample : @argo.Profile
  knots : Array[Knot]
}

///|
/// Specific volume anomaly (m³/kg) relative to SSO, CT=0 at the same
/// pressure. The input section must have been converted from this profile.
fn station(sample : @argo.Profile, cast : @changes.Cast) -> Station raise {
  guard cast.primary &&
    sample.index == 0 &&
    sample.position_qc == 1 &&
    sample.time_qc == 1 &&
    sample.lat.abs() >= 5 &&
    sample.lat.abs() < 90 else {
    raise @pipeline.Invalid(
      "Flow requires QC 1 primary stations at absolute latitudes 5 to below 90 degrees.",
    )
  }
  let knots : Array[Knot] = []
  for r in cast.section.readings() {
    let obs = sample.levels[knots.length()]
    let p = obs.p_dbar
    guard r.level == obs.index &&
      @seawater.state(35.16504, 0, p) is Some(standard) else {
      raise @pipeline.Invalid("Invalid pressure level.")
    }
    knots.push({
      level: r.level,
      p,
      depth: r.depth_m,
      anomaly: 1 / r.values.rho_kg_m3 - 1 / standard.rho_kg_m3,
    })
  }
  { sample, knots, }
}

///|
/// Integral from target to reference, m²/s². Use the trapezoid rule over
/// original intervals, clipping end segments by linear interpolation of
/// specific volume anomaly. The full interval must be observed continuously.
fn height(knots : Array[Knot], target : Double, reference : Double) -> Double? {
  guard knots.length() >= 2 && target >= 0 && reference >= 0 else {
    return None
  }
  let top = target.min(reference)
  let bottom = target.max(reference)
  guard top >= knots[0].p && bottom <= knots[knots.length() - 1].p else {
    return None
  }
  let mut integral = 0.0
  for i in 1..<knots.length() {
    let a = knots[i - 1]
    let b = knots[i]
    if b.p <= top {
      continue
    }
    if a.p >= bottom {
      break
    }
    guard b.level - a.level == 1 && b.depth - a.depth <= 100 else {
      return None
    }
    let lo = top.max(a.p)
    let hi = bottom.min(b.p)
    let fraction = (lo - a.p + (hi - a.p)) / (2 * (b.p - a.p))
    integral += (hi - lo) * (a.anomaly + fraction * (b.anomaly - a.anomaly))
  }
  // One dbar = 10,000 Pa. A target below the reference reverses the integral.
  Some(integral * (if target > reference { -10000.0 } else { 10000.0 }))
}

///|
/// Project policy for a local, approximately synoptic section. The stations
/// must differ, be 1..500 km apart and observed no more than one day apart.
/// The velocity is the component perpendicular to A→B, positive to its left.
/// Use great-circle surface distance and Coriolis at mean latitude.
fn geometry(a : @argo.Profile, b : @argo.Profile) -> (Double, Double) raise {
  let center : @profiles.Near = { lon: a.lon, lat: a.lat, radius_km: 0, }
  guard a.wmo != b.wmo &&
    a.lat * b.lat > 0 &&
    (b.juld - a.juld).abs() <= 1 &&
    center.distance_km(b.lon, b.lat) is Some(km) &&
    km >= 1 &&
    km <= 500 else {
    raise @pipeline.Invalid(
      "Expected two distinct floats in one hemisphere, 1..500 km and at most 24 hours apart.",
    )
  }
  let f = 2.0 * 7.292115e-5 * @math.sin((a.lat + b.lat) * @math.PI / 360)
  (km, f)
}

///|
/// Both dynamic heights use identical isobars. A zero at the reference
/// expresses relative velocity only. No absolute flow or along-track
/// component is determined by this calculation.
fn flow_rows(
  first : Station,
  second : Station,
  ref_dbar : Double,
  pressures : Array[Double],
) -> Array[Json] raise {
  let a = first.sample
  let b = second.sample
  let (distance_km, f) = geometry(a, b)
  let result : Array[Json] = []
  for p in pressures {
    guard height(first.knots, p, ref_dbar) is Some(x) &&
      height(second.knots, p, ref_dbar) is Some(y) else {
      raise @pipeline.Invalid(
        "Both casts must continuously cover the target and reference pressures.",
      )
    }
    result.push({
      "kind": "geostrophic",
      "first_wmo": Json(a.wmo),
      "first_cycle": Json(a.cycle),
      "second_wmo": Json(b.wmo),
      "second_cycle": Json(b.cycle),
      "first_lon": Json(a.lon),
      "first_lat": Json(a.lat),
      "second_lon": Json(b.lon),
      "second_lat": Json(b.lat),
      "time_offset_h": Json((b.juld - a.juld) * 24),
      "distance_km": Json(distance_km),
      "coriolis_s_inv": Json(f),
      "reference_dbar": Json(ref_dbar),
      "pressure_dbar": Json(p),
      "first_dynamic_m2_s2": Json(x),
      "second_dynamic_m2_s2": Json(y),
      "left_relative_m_s": Json((y - x) / (f * distance_km * 1000)),
    })
  }
  result
}
