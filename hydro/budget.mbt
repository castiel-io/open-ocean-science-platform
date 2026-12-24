///|
/// The heat interval and the mixed layer criterion are independent.
pub(all) struct Window {
  top_m : Double
  bottom_m : Double
  reference_m : Double
  threshold_kg_m3 : Double
}

///|
pub(all) struct Budget {
  heat_j_m2 : Double?
  mld_m : Double?
}

///|
fn Window::valid(self : Window) -> Bool {
  self.top_m >= 0 &&
  self.bottom_m > self.top_m &&
  self.bottom_m <= 12000 &&
  self.reference_m >= 0 &&
  self.reference_m < 12000 &&
  self.threshold_kg_m3 > 0 &&
  self.threshold_kg_m3 < 200
}

///|
/// Heat relative to zero Conservative Temperature and the first increase in
/// sigma0 above its reference. Both diagnostics retain their own gaps.
pub fn budget(section : @seawater.Section, window : Window) -> Budget? {
  guard window.valid() else { return None }
  let samples : Array[@column.Sample] = []
  for r in section.readings() {
    samples.push({
      level: r.level,
      depth_m: r.depth_m,
      ct_c: r.values.ct_c,
      rho_kg_m3: r.values.rho_kg_m3,
      sigma0_kg_m3: r.values.sigma0_kg_m3,
    })
  }
  Some({
    heat_j_m2: @column.heat_content(samples, window.top_m, window.bottom_m),
    mld_m: @column.mixed_layer_depth(
      samples,
      window.reference_m,
      window.threshold_kg_m3,
    ),
  })
}

///|
fn number(value : Double?) -> Json {
  match value {
    None => Json::null()
    Some(n) => Json(n)
  }
}

///|
fn delta(a : Double?, b : Double?) -> Json {
  match (a, b) {
    (Some(x), Some(y)) => Json(y - x)
    _ => Json::null()
  }
}

///|
fn key(c : @changes.Cast) -> String {
  "\{c.wmo}/\{c.direction}/\{c.cycle}"
}

///|
/// All distinct cycles of the same float and direction, in cycle order.
/// Do not impute missing heat or mixed layer observations from the other cast.
fn budgets(casts : Array[@changes.Cast], w : Window) -> Array[Json] raise {
  let primary = casts.filter(c => c.primary)
  guard primary.length() <= 64 && @changes.pairs(primary, []) is Some(pairs) else {
    raise @pipeline.Invalid("Expected at most 64 unique primary casts.")
  }
  let by_cycle : Map[String, Budget] = Map([])
  let rows : Array[Json] = []
  for c in casts {
    guard budget(c.section, w) is Some(b) else {
      raise @pipeline.Invalid("Invalid heat interval or mixed layer settings.")
    }
    if c.primary {
      by_cycle[key(c)] = b
    }
    rows.push({
      "kind": "budget",
      "wmo": Json(c.wmo),
      "direction": Json(c.direction),
      "cycle": Json(c.cycle),
      "profile": Json(c.profile),
      "primary": Json(c.primary),
      "time_qc": Json(c.time_qc),
      "lon": Json(c.lon),
      "lat": Json(c.lat),
      "top_m": Json(w.top_m),
      "bottom_m": Json(w.bottom_m),
      "reference_m": Json(w.reference_m),
      "threshold_kg_m3": Json(w.threshold_kg_m3),
      "heat_j_m2": number(b.heat_j_m2),
      "mld_m": number(b.mld_m),
    })
  }
  for pair in pairs {
    let a = pair.earlier
    let b = pair.later
    let first = by_cycle[key(a)]
    let last = by_cycle[key(b)]
    rows.push({
      "kind": "budget_change",
      "wmo": Json(a.wmo),
      "direction": Json(a.direction),
      "first": Json(a.cycle),
      "last": Json(b.cycle),
      "first_qc": Json(a.time_qc),
      "last_qc": Json(b.time_qc),
      "separation_km": Json(pair.separation_km),
      "top_m": Json(w.top_m),
      "bottom_m": Json(w.bottom_m),
      "reference_m": Json(w.reference_m),
      "threshold_kg_m3": Json(w.threshold_kg_m3),
      "heat_delta_j_m2": delta(first.heat_j_m2, last.heat_j_m2),
      "mld_delta_m": delta(first.mld_m, last.mld_m),
    })
  }
  rows
}
