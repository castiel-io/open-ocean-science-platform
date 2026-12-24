///|
/// Fractions are measured from the first station of each adjacent pair.
/// Each sigma is supplied at section depths, after any vertical processing.
priv struct Blend {
  field : String
  unit : String
  max_km : Double
  fractions : Array[Double]
  sigma : Array[Double]
}

///|
fn blend_settings(text : String, errors : String, count : Int32) -> Blend raise {
  guard text.split_once(",") is Some((name, rest)) else {
    raise @pipeline.Invalid(
      "Expected field,max_km and 1..16 interior fractions.",
    )
  }
  let unit = match name {
    "ct" => "degC"
    "sa" => "g/kg"
    "rho" | "sigma0" => "kg/m3"
    "speed" => "m/s"
    _ => raise @pipeline.Invalid("Expected ct, sa, rho, sigma0 or speed.")
  }
  let args = values(rest.to_owned(), 17)
  guard args.length() >= 2 && args[0] >= 1 && args[0] <= 500 else {
    raise @pipeline.Invalid(
      "Expected maximum spacing 1..500 km and at least one fraction.",
    )
  }
  let fractions = []
  let mut prior = 0.0
  for i in 1..<args.length() {
    let f = args[i]
    guard f > prior && f < 1 else {
      raise @pipeline.Invalid(
        "Expected increasing fractions strictly between 0 and 1.",
      )
    }
    fractions.push(f)
    prior = f
  }
  let sigma = values(errors, 32)
  guard sigma.length() == count else {
    raise @pipeline.Invalid("Supply one standard uncertainty per station.")
  }
  for s in sigma {
    guard s >= 0 && !s.is_inf() else {
      raise @pipeline.Invalid(
        "Expected finite nonnegative standard uncertainties.",
      )
    }
  }
  { field: name.to_owned(), unit, max_km: args[0], fractions, sigma, }
}

///|
fn Blend::scalar(self : Blend, v : @seawater.Values) -> Double {
  match self.field {
    "ct" => v.ct_c
    "sa" => v.sa_g_kg
    "rho" => v.rho_kg_m3
    "sigma0" => v.sigma0_kg_m3
    _ => v.speed_m_s
  }
}

///|
/// Propagate only uncorrelated input uncertainties through the horizontal
/// linear combination. No assumption on the distribution or unresolved
/// horizontal structure. https://physics.nist.gov/cuu/Uncertainty/combination.html
fn between_rows(
  sites : Array[Site],
  depths : Array[Double],
  cfg : Blend,
) -> Array[Json] {
  let out : Array[Json] = []
  for i in 1..<sites.length() {
    let a = sites[i - 1]
    let b = sites[i]
    let km = b.leg_km.unwrap()
    let link = if b.link == "local" && km > cfg.max_km {
      "spacing"
    } else {
      b.link
    }
    for f in cfg.fractions {
      let u = @math.hypot((1.0 - f) * cfg.sigma[i - 1], f * cfg.sigma[i])
      let levels : Array[Json] = []
      for j, z in depths {
        let left = cell_values(a.cells[j])
        let right = cell_values(b.cells[j])
        let (status, value) = if link != "local" {
          ("blocked", None)
        } else if left is Some(x) && right is Some(y) {
          ("linear", Some((1.0 - f) * cfg.scalar(x) + f * cfg.scalar(y)))
        } else {
          ("missing", None)
        }
        levels.push({
          "depth_m": Json(z),
          "method": Json(status),
          "value": number(value),
          "standard_uncertainty": number(value.map(_ => u)),
        })
      }
      out.push({
        "kind": "section_between",
        "from_station": Json(i - 1),
        "to_station": Json(i),
        "fraction": Json(f),
        "distance_km": Json(a.distance_km + f * km),
        "leg_km": Json(km),
        "max_km": Json(cfg.max_km),
        "time_offset_h": number(b.offset_h),
        "link": Json(link),
        "field": Json(cfg.field),
        "unit": Json(cfg.unit),
        "sigma_from": Json(cfg.sigma[i - 1]),
        "sigma_to": Json(cfg.sigma[i]),
        "levels": Json::array(levels),
      })
    }
  }
  out
}
