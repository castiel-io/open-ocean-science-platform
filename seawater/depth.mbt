///|
/// TEOS-10 Appendix K. Integrate v(35.16504, 0, p) from 0 to p.
/// H / (1e8 Pa) = sum b[k] * (p / 10000 dbar)^(k + 1).
let integrated_volume : Array[Double] = [
  0.00097266138548438723, -0.000022529566055804651, 0.0000023769096553090426, -1.6642948699420781e-7,
  -5.9881088944657543e-9, -2.107876881e-9, 2.8019291328571429e-10,
]

///|
fn enthalpy(p : Double) -> (Double, Double) {
  let x = p / 10000.0
  let mut h = 0.0
  let mut slope = 0.0
  for k = integrated_volume.length() - 1; k >= 0; k = k - 1 {
    h = h * x + integrated_volume[k]
    slope = slope * x + (k + 1).to_double() * integrated_volume[k]
  }
  (p * 10000 * h, 10000 * slope)
}

///|
fn surface_gravity(lat : Double) -> Double {
  let s = @math.sin(lat * (@math.PI / 180.0))
  let q = s * s
  9.780327 * (1.0 + q * (0.0052792 + q * 0.0000232))
}

///|
let gravity_gradient : Double = 2.26e-7

///|
/// Positive depth in metres from sea pressure in dbar and latitude in degrees.
/// The dynamic height anomaly and sea surface geopotential are both set to zero.
pub fn depth_m(p_dbar : Double, lat : Double) -> Double? {
  guard p_dbar >= 0 && p_dbar <= 12000 && lat.abs() <= 90 else { return None }
  let (h, _) = enthalpy(p_dbar)
  let d = h / surface_gravity(lat)
  Some(2.0 * d / (1.0 + (1.0 + 2.0 * gravity_gradient * d).sqrt()))
}

///|
/// Invert the same hydrostatic relation within its local 0..12000 dbar range.
pub fn pressure_dbar(depth : Double, lat : Double) -> Double? {
  guard depth_m(12000, lat) is Some(limit) && depth >= 0 && depth <= limit else {
    return None
  }
  if depth == limit {
    return Some(12000)
  }
  let target = depth *
    surface_gravity(lat) *
    (1 + 0.5 * gravity_gradient * depth)
  let mut p = depth
  for _ in 0..<5 {
    let (h, slope) = enthalpy(p)
    p -= (h - target) / slope
  }
  Some(if p > 12000 { 12000 } else { p })
}
