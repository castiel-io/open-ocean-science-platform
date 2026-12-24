///|
/// Cumulative distance in the direction of the transect. All salinities
/// are Practical Salinity on the same scale. None marks a missing station.
pub(all) struct Station {
  km : Double
  salinity : Double?
}

///|
pub(all) struct Exchange {
  inflow_m3_s : Double
  outflow_m3_s : Double
  volume_residual_m3_s : Double
  salinity_flux_residual_m3_s : Double
}

///|
/// Steady Knudsen balance with a possibly brackish river input.
/// Both flow rates are positive magnitudes. The salinity flux uses
/// dimensionless Practical Salinity as a tracer under constant density.
pub fn exchange(
  river_m3_s : Double,
  river : Double,
  inflow : Double,
  outflow : Double,
) -> Exchange? {
  guard river_m3_s > 0 &&
    river_m3_s <= 1.0e7 &&
    river >= 0 &&
    river < outflow &&
    inflow <= 50 &&
    inflow - outflow >= 0.01 - 1.0e-12 else {
    return None
  }
  let into = river_m3_s * (outflow - river) / (inflow - outflow)
  let away = river_m3_s + into
  Some({
    inflow_m3_s: into,
    outflow_m3_s: away,
    volume_residual_m3_s: river_m3_s + into - away,
    salinity_flux_residual_m3_s: river_m3_s * river +
    into * inflow -
    away * outflow,
  })
}

///|
fn number(x : Double?) -> Json {
  match x {
    Some(v) => Json(v)
    None => Json::null()
  }
}

///|
/// Account for cancellation when two large station coordinates are
/// subtracted. Use the same tolerance on every edge and coverage check.
fn spacing_error(a : Double, b : Double) -> Double {
  4.440892098500626e-16 * (a + b)
}

///|
fn connected(a : Double, b : Double, gap : Double) -> Bool {
  (b - a).abs() <= gap + spacing_error(a, b)
}

///|
/// Stop at the last supported station if the neighbouring point cannot
/// bound a crossing. Only interpolate within a single connected leg.
fn edge(
  points : Array[Station],
  states : Array[String],
  fractions : Array[Double?],
  i : Int32,
  step : Int32,
  threshold : Double,
  max_gap : Double,
) -> (Double, String) {
  let a = points[i]
  let j = i + step
  guard j >= 0 && j < points.length() else { return (a.km, "edge") }
  let b = points[j]
  guard states[j] == "ambient" || states[j] == "plume" else {
    return (a.km, states[j])
  }
  guard connected(a.km, b.km, max_gap) else { return (a.km, "gap") }
  let f = fractions[i].unwrap()
  let t = (f - threshold) / (f - fractions[j].unwrap())
  (a.km + (b.km - a.km) * t, "crossing")
}

///|
/// Fresh-endmember fraction under conservative two-endmember mixing.
/// Every fraction at or above threshold belongs to a candidate plume.
/// Connected spans include only the supported part of the transect.
pub fn transect(
  points : Array[Station],
  river : Double,
  sea : Double,
  threshold : Double,
  max_gap_km : Double,
  detail~ : Bool = false,
) -> Array[Json] raise {
  guard points.length() >= 2 &&
    points.length() <= 65536 &&
    river >= 0 &&
    sea <= 50 &&
    sea - river >= 0.01 - 1.0e-12 &&
    threshold > 0 &&
    threshold <= 1 &&
    max_gap_km > 0 &&
    max_gap_km <= 40080 else {
    fail("Check endmembers, threshold, maximum spacing and station count.")
  }
  let limit = if threshold == 1 {
    river
  } else {
    sea - threshold * (sea - river)
  }
  guard limit < sea else { fail("Threshold is too small to resolve.") }
  let mut prev = -1.0
  let mut used = 0
  let mut outside = 0
  let states = []
  let fractions : Array[Double?] = []
  for p in points {
    guard p.km >= 0 &&
      p.km <= 40080 &&
      (prev < 0 || p.km - prev >= 1.0e-6 - spacing_error(p.km, prev)) else {
      fail("Expected increasing station distances in km.")
    }
    if p.salinity is Some(s) {
      guard s >= 0 && s <= 50 else {
        fail("Expected Practical Salinity in 0..50.")
      }
      if s >= river && s <= sea {
        used += 1
        // The salinity of an exact crossing may round to either side.
        // Preserve pure endmembers even for thresholds very close to zero.
        let f = if s > river &&
          s < sea &&
          threshold < 1 &&
          (s - limit).abs() <= 8.881784197001252e-16 * sea {
          threshold
        } else {
          (sea - s) / (sea - river)
        }
        fractions.push(Some(f))
        states.push(if f >= threshold { "plume" } else { "ambient" })
      } else {
        outside += 1
        states.push("outside")
        fractions.push(None)
      }
    } else {
      states.push("missing")
      fractions.push(None)
    }
    prev = p.km
  }
  let out = [Json::null()]
  let mut covered = 0.0
  for i, p in points {
    let fraction = fractions[i]
    let mut gradient = None
    if fraction is Some(_) {
      let s = p.salinity.unwrap()
      if i > 0 && fractions[i - 1] is Some(_) {
        let dx = p.km - points[i - 1].km
        if connected(p.km, points[i - 1].km, max_gap_km) {
          covered += dx
          gradient = Some((s - points[i - 1].salinity.unwrap()) / dx)
        }
      }
    }
    if detail {
      out.push({
        "kind": "estuary_station",
        "km": Json(p.km),
        "salinity": number(p.salinity),
        "status": Json(states[i]),
        "fresh_fraction": number(fraction),
        "gradient_per_km": number(gradient),
      })
    }
  }
  let spans : Array[Json] = []
  let mut length = 0.0
  let mut i = 0
  while i < points.length() {
    if states[i] != "plume" {
      i += 1
      continue
    }
    let first = i
    while i + 1 < points.length() &&
          states[i + 1] == "plume" &&
          connected(points[i + 1].km, points[i].km, max_gap_km) {
      i += 1
    }
    let (start, left) = edge(
      points, states, fractions, first, -1, threshold, max_gap_km,
    )
    let (end, right) = edge(
      points, states, fractions, i, 1, threshold, max_gap_km,
    )
    length += end - start
    spans.push({
      "start_km": Json(start),
      "end_km": Json(end),
      "length_km": Json(end - start),
      "start_type": Json(left),
      "end_type": Json(right),
      "stations": Json(i - first + 1),
    })
    i += 1
  }
  out[0] = {
    "kind": "estuary",
    "river_salinity": Json(river),
    "sea_salinity": Json(sea),
    "threshold": Json(threshold),
    "limit_salinity": Json(limit),
    "max_gap_km": Json(max_gap_km),
    "stations": Json(points.length()),
    "used": Json(used),
    "outside": Json(outside),
    "missing": Json(points.length() - used - outside),
    "covered_km": Json(covered),
    "plume_km": if covered > 0 {
      Json(length)
    } else {
      Json::null()
    },
    "spans": Json::array(spans),
  }
  out
}
