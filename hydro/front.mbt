///|
/// A user-specified scale per kilometre, without a default detection limit.
priv struct Criterion {
  field : String
  threshold : Double
}

///|
fn criterion(text : String) -> Criterion raise {
  guard text.length() <= 72 &&
    text.split(",").to_array() is [name, raw] &&
    (name == "ct" || name == "sa" || name == "rho" || name == "sigma0") &&
    values(raw.to_owned(), 1) is [threshold] &&
    threshold > 0 &&
    !threshold.is_inf() else {
    raise @pipeline.Invalid(
      "Expected ct, sa, rho or sigma0 and a positive finite threshold per km.",
    )
  }
  { field: name.to_owned(), threshold, }
}

///|
/// Centered on a station interval, not a location inferred inside the leg.
/// Do not difference across an invalid pair or skip an intervening station.
fn front_rows(
  sites : Array[Site],
  depths : Array[Double],
  rule : Criterion,
) -> Array[Json] {
  let result = [Json::null()]
  let mut usable = 0
  let mut hits = 0
  let mut largest = -1.0
  let mut strongest = Json::null()
  for i in 1..<sites.length() {
    let a = sites[i - 1]
    let b = sites[i]
    let km = b.leg_km.unwrap()
    for j, z in depths {
      let left = cell_values(a.cells[j])
      let right = cell_values(b.cells[j])
      let mut candidate = Json::null()
      let mut maximum = false
      let gradients : @seawater.Values? = if b.link == "local" &&
        left is Some(x) &&
        right is Some(y) {
        let g : @seawater.Values = {
          sa_g_kg: (y.sa_g_kg - x.sa_g_kg) / km,
          ct_c: (y.ct_c - x.ct_c) / km,
          rho_kg_m3: (y.rho_kg_m3 - x.rho_kg_m3) / km,
          sigma0_kg_m3: (y.sigma0_kg_m3 - x.sigma0_kg_m3) / km,
          speed_m_s: (y.speed_m_s - x.speed_m_s) / km,
        }
        let signed = match rule.field {
          "ct" => g.ct_c
          "sa" => g.sa_g_kg
          "rho" => g.rho_kg_m3
          _ => g.sigma0_kg_m3
        }
        usable += 1
        let magnitude = signed.abs()
        let hit = magnitude >= rule.threshold
        if hit {
          hits += 1
        }
        candidate = Json(hit)
        if magnitude > largest {
          largest = magnitude
          maximum = true
        }
        Some(g)
      } else {
        None
      }
      let row : Json = {
        "kind": "section_gradient",
        "from_station": Json(i - 1),
        "to_station": Json(i),
        "first_wmo": Json(a.sample.wmo),
        "second_wmo": Json(b.sample.wmo),
        "leg_km": Json(km),
        "time_offset_h": number(b.offset_h),
        "link": Json(b.link),
        "depth_m": Json(z),
        "ct_c_per_km": number(gradients.map(x => x.ct_c)),
        "sa_g_kg_per_km": number(gradients.map(x => x.sa_g_kg)),
        "rho_kg_m3_per_km": number(gradients.map(x => x.rho_kg_m3)),
        "sigma0_kg_m3_per_km": number(gradients.map(x => x.sigma0_kg_m3)),
        "speed_m_s_per_km": number(gradients.map(x => x.speed_m_s)),
        "field": Json(rule.field),
        "threshold_per_km": Json(rule.threshold),
        "candidate": candidate,
      }
      if maximum {
        strongest = row
      }
      result.push(row)
    }
  }
  result[0] = {
    "kind": "front_summary",
    "field": Json(rule.field),
    "threshold_per_km": Json(rule.threshold),
    "eligible": Json(usable),
    "candidates": Json(hits),
    "unavailable": Json(result.length() - 1 - usable),
    "strongest": strongest,
  }
  result
}
