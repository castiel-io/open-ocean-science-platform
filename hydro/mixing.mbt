///|
/// Three prescribed water types in the (absolute salinity, conservative
/// temperature) plane. This inversion assumes both tracers mix linearly.
priv struct Endmembers {
  sa : Array[Double]
  ct : Array[Double]
  area2 : Double
}

///|
fn endmembers(text : String) -> Endmembers raise {
  guard values(text, 6) is [a, b, c, d, e, f] else {
    raise @pipeline.Invalid(
      "Expected three pairs of SA (g/kg) and CT (degrees C).",
    )
  }
  let sa = [a, c, e]
  let ct = [b, d, f]
  let mut scale = 0.0
  for i in 0..<3 {
    guard sa[i] >= 0 && sa[i] <= 42 && ct[i] >= -4 && ct[i] <= 42 else {
      raise @pipeline.Invalid(
        "Expected endmembers in SA 0..42 g/kg and CT -4..42 degrees C.",
      )
    }
    let j = (i + 1) % 3
    let x = sa[i] - sa[j]
    let y = ct[i] - ct[j]
    scale = scale.max(x * x + y * y)
  }
  let area2 = (c - a) * (f - b) - (d - b) * (e - a)
  // Reject indistinguishable or nearly collinear vertices in these units.
  guard area2.abs() > 1.0e-8 * scale.max(1) else {
    raise @pipeline.Invalid(
      "The three water types must form a well-resolved triangle.",
    )
  }
  { sa, ct, area2, }
}

///|
/// Barycentric coordinates solve two tracer balances and sum(f)=1.
/// Only roundoff at the triangle boundary is tolerated. No projection
/// of out-of-domain samples onto the nearest edge.
fn Endmembers::fractions(
  self : Endmembers,
  salt : Double,
  temp : Double,
) -> Array[Double]? {
  let x = salt - self.sa[0]
  let y = temp - self.ct[0]
  let b = (x * (self.ct[2] - self.ct[0]) - y * (self.sa[2] - self.sa[0])) /
    self.area2
  let c = ((self.sa[1] - self.sa[0]) * y - (self.ct[1] - self.ct[0]) * x) /
    self.area2
  let weights = [1.0 - b - c, b, c]
  let mut sum = 0.0
  for i, w in weights {
    guard w >= -1.0e-10 && w <= 1.0 + 1.0e-10 else { return None }
    if w.abs() <= 1.0e-10 {
      weights[i] = 0
    }
    sum += weights[i]
  }
  Some(weights.map(v => v / sum))
}

///|
fn mixing_row(
  p : @argo.Profile,
  cast : @changes.Cast?,
  tri : Endmembers,
) -> Json {
  let points : Array[Json] = []
  let mut outside = 0
  if cast is Some(c) {
    for r in c.section.readings() {
      let v = r.values
      let (status, fractions, dominant) : (String, Json, Json) = match
        tri.fractions(v.sa_g_kg, v.ct_c) {
        None => {
          outside += 1
          ("outside", Json::null(), Json::null())
        }
        Some(w) => {
          let largest = w[0].max(w[1]).max(w[2])
          let mut contributors = 0
          let mut winners = 0
          let mut index = 0
          for i, f in w {
            if f > 0 {
              contributors += 1
            }
            if largest - f <= 1.0e-10 {
              winners += 1
              index = i
            }
          }
          let status = match contributors {
            1 => "vertex"
            2 => "edge"
            _ => "inside"
          }
          (
            status,
            Json(w),
            if winners == 1 {
              Json(index)
            } else {
              Json::null()
            },
          )
        }
      }
      points.push({
        "level": Json(r.level),
        "depth_m": Json(r.depth_m),
        "sa_g_kg": Json(v.sa_g_kg),
        "ct_c": Json(v.ct_c),
        "status": Json(status),
        "fractions": fractions,
        "dominant": dominant,
      })
    }
  }
  {
    "kind": "water_mass",
    "wmo": Json(p.wmo),
    "cycle": Json(p.cycle),
    "profile": Json(p.index),
    "status": Json(p.status),
    "endmember_sa_g_kg": Json(tri.sa),
    "endmember_ct_c": Json(tri.ct),
    "eligible": Json(points.length() - outside),
    "outside": Json(outside),
    "levels": Json::array(points),
  }
}
