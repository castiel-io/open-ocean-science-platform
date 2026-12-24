///|
/// A single seawater sample. Keep the original level number after quality
/// filtering. Depth is positive down, CT is Conservative Temperature in °C,
/// rho is in-situ density and sigma0 is the potential density anomaly at
/// zero sea pressure. Both densities use kg/m³.
pub(all) struct Sample {
  level : Int32
  depth_m : Double
  ct_c : Double
  rho_kg_m3 : Double
  sigma0_kg_m3 : Double
}

///|
fn ordered(samples : Array[Sample]) -> Bool {
  if samples.length() < 2 {
    return false
  }
  for i, b in samples {
    guard b.level >= 0 && b.depth_m >= 0.0 && b.depth_m <= 12000.0 else {
      return false
    }
    if i > 0 {
      let a = samples[i - 1]
      if b.level <= a.level || b.depth_m <= a.depth_m {
        return false
      }
    }
  }
  true
}

///|
fn adjacent(a : Sample, b : Sample) -> Bool {
  b.level - a.level == 1 && b.depth_m - a.depth_m <= 100.0
}

///|
/// The first depth where sigma0 reaches its reference value plus a positive
/// threshold in kg/m³. A common choice is 10 m and 0.03 kg/m³. Interpolate
/// linearly in depth, keeping any signed inversions intact. Return None on
/// incomplete coverage, a missing level or a gap over 100 m before the
/// crossing, or when no crossing is observed. Only sigma0 is needed here.
pub fn mixed_layer_depth(
  samples : Array[Sample],
  reference_m : Double,
  threshold_kg_m3 : Double,
) -> Double? {
  guard ordered(samples) &&
    reference_m >= samples[0].depth_m &&
    reference_m < samples[samples.length() - 1].depth_m &&
    threshold_kg_m3 > 0.0 &&
    threshold_kg_m3 < 200.0 else {
    return None
  }
  let mut target : Double? = None
  for i in 1..<samples.length() {
    let b = samples[i]
    if b.depth_m <= reference_m {
      continue
    }
    let a = samples[i - 1]
    let left = a.sigma0_kg_m3
    let right = b.sigma0_kg_m3
    guard adjacent(a, b) && left.abs() < 100.0 && right.abs() < 100.0 else {
      return None
    }
    let dz = b.depth_m - a.depth_m
    let limit = match target {
      Some(value) => value
      None => {
        let u = (reference_m - a.depth_m) / dz
        let base = left + u * (right - left)
        let value = base + threshold_kg_m3
        guard value > base else { return None }
        target = Some(value)
        value
      }
    }
    if right >= limit && left < limit {
      let w = (limit - left) / (right - left)
      let depth = a.depth_m + w * dz
      guard depth > reference_m else { return None }
      return Some(depth)
    }
  }
  None
}

///|
/// Heat per unit horizontal area (J/m²), referenced to CT = 0 °C. Integrate
/// the piecewise linear volumetric potential enthalpy rho * cp0 * CT, with
/// cp0 = 3991.86795711963 J/(kg K). The endpoints must be covered. Reject
/// skipped levels or intervals wider than 100 m inside the requested range.
/// Only CT (−5 to 50 °C) and in-situ density (900 to 1200 kg/m³) are needed.
pub fn heat_content(
  samples : Array[Sample],
  top_m : Double,
  bottom_m : Double,
) -> Double? {
  guard ordered(samples) &&
    top_m >= samples[0].depth_m &&
    bottom_m > top_m &&
    bottom_m <= samples[samples.length() - 1].depth_m else {
    return None
  }
  let mut integral = 0.0
  for i in 1..<samples.length() {
    let a = samples[i - 1]
    let b = samples[i]
    if b.depth_m <= top_m {
      continue
    }
    if a.depth_m >= bottom_m {
      break
    }
    guard adjacent(a, b) else { return None }
    guard a.ct_c >= -5.0 &&
      a.ct_c <= 50.0 &&
      b.ct_c >= -5.0 &&
      b.ct_c <= 50.0 &&
      a.rho_kg_m3 >= 900.0 &&
      a.rho_kg_m3 <= 1200.0 &&
      b.rho_kg_m3 >= 900.0 &&
      b.rho_kg_m3 <= 1200.0 else {
      return None
    }
    let lo = if top_m > a.depth_m { top_m } else { a.depth_m }
    let hi = if bottom_m < b.depth_m { bottom_m } else { b.depth_m }
    // A linear segment's average equals its value at the clipped midpoint.
    let w = (lo - a.depth_m + (hi - a.depth_m)) /
      (2.0 * (b.depth_m - a.depth_m))
    let left = a.rho_kg_m3 * a.ct_c
    let right = b.rho_kg_m3 * b.ct_c
    integral += (hi - lo) * (left + w * (right - left))
  }
  Some(3991.86795711963 * integral)
}
