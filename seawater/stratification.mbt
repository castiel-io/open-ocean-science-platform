///|
/// Keep the sampling index from the original cast before filtering.
pub(all) struct Parcel {
  level : Int32
  p_dbar : Double
  sa_g_kg : Double
  ct_c : Double
}

///|
/// Squared buoyancy frequency and both contributions are in s^-2.
pub(all) struct Interval {
  top_m : Double
  bottom_m : Double
  mid_dbar : Double
  thermal : Double
  haline : Double
  n2 : Double
}

///|
fn supported(r : Parcel) -> Bool {
  r.level >= 0 &&
  r.p_dbar >= 0 &&
  r.p_dbar <= 10000 &&
  r.sa_g_kg >= 0 &&
  r.sa_g_kg <= 42 &&
  r.ct_c >= -4 &&
  r.ct_c <= 42
}

///|
/// TEOS-10 equation 3.10.2. The separation is in Pa, positive down.
/// Use mean gravity and properties of the midpoint in SA, CT and pressure.
/// Preserve negative N². No inference about overturning is made.
pub fn buoyancy(a : Parcel, b : Parcel, lat : Double) -> Interval? {
  guard supported(a) &&
    supported(b) &&
    b.level - a.level == 1 &&
    b.p_dbar > a.p_dbar else {
    return None
  }
  guard depth_m(a.p_dbar, lat) is Some(top_m) &&
    depth_m(b.p_dbar, lat) is Some(bottom_m) &&
    bottom_m > top_m else {
    return None
  }
  let mid_dbar = (a.p_dbar + b.p_dbar) * 0.5
  guard state((a.sa_g_kg + b.sa_g_kg) * 0.5, (a.ct_c + b.ct_c) * 0.5, mid_dbar)
    is Some(r) else {
    return None
  }
  let g = surface_gravity(lat) *
    (1.0 + gravity_gradient * (top_m + bottom_m) * 0.5)
  let factor = g * g * r.rho_kg_m3 / ((b.p_dbar - a.p_dbar) * 10000.0)
  let thermal = -factor * r.alpha * (b.ct_c - a.ct_c)
  let haline = factor * r.beta * (b.sa_g_kg - a.sa_g_kg)
  let n2 = thermal + haline
  guard !n2.is_nan() && !n2.is_inf() else { return None }
  Some({ top_m, bottom_m, mid_dbar, thermal, haline, n2, })
}

///|
/// Select the largest positive N², breaking ties in favour of the shallower
/// pair. Only complete intervals at or below the requested depth are eligible.
/// Skip missing levels and gaps over 100 m. Reject an unordered cast.
pub fn strongest(
  samples : Array[Parcel],
  lat : Double,
  below_m : Double,
) -> Interval? {
  guard lat.abs() <= 90 && below_m >= 0 && below_m <= 12000 else { return None }
  let mut peak = 0.0
  let mut result : Interval? = None
  for i, b in samples {
    guard supported(b) else { return None }
    if i == 0 {
      continue
    }
    let a = samples[i - 1]
    guard b.level > a.level && b.p_dbar > a.p_dbar else { return None }
    if b.level - a.level > 1 {
      continue
    }
    guard buoyancy(a, b, lat) is Some(pair) else { return None }
    if pair.top_m >= below_m &&
      pair.bottom_m - pair.top_m <= 100 &&
      pair.n2 > peak {
      peak = pair.n2
      result = Some(pair)
    }
  }
  result
}
