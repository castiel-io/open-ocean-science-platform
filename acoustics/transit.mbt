///|
/// Depth increases downward. Preserve original level numbers to detect missing data.
pub(all) struct Sample {
  level : Int32
  depth_m : Double
  speed_m_s : Double
}

///|
/// A vertical path through a piecewise linear sound speed profile.
pub(all) struct Transit {
  one_way_s : Double
  two_way_s : Double
  effective_speed_m_s : Double
  bias_at_1500_m : Double
}

///|
/// The limits bound this example to ocean profiles and reject non-finite values.
fn valid(samples : Array[Sample]) -> Bool {
  if samples.is_empty() {
    return false
  }
  for i, p in samples {
    guard p.level >= 0 &&
      p.depth_m >= 0.0 &&
      p.depth_m <= 12000.0 &&
      p.speed_m_s >= 1200.0 &&
      p.speed_m_s <= 1900.0 else {
      return false
    }
    if i > 0 &&
      (p.level <= samples[i - 1].level || p.depth_m <= samples[i - 1].depth_m) {
      return false
    }
  }
  true
}

///|
/// Earliest sampled minimum. No interpolation or extrapolation.
pub fn minimum(samples : Array[Sample]) -> Sample? {
  guard valid(samples) else { return None }
  let mut m = samples[0]
  for p in samples {
    if p.speed_m_s < m.speed_m_s {
      m = p
    }
  }
  Some(m)
}

///|
/// Integrate 1/c analytically. Express the log ratio in terms of atanh to avoid
/// subtracting nearly equal logarithms. Use the even series near zero.
fn segment(h : Double, a : Double, b : Double) -> Double {
  let u = (b - a) / (b + a)
  let ratio = if u.abs() < 0.001 {
    let q = u * u
    1.0 + q * (1.0 / 3.0 + q / 5.0)
  } else {
    @math.atanh(u) / u
  }
  2.0 * h * ratio / (b + a)
}

///|
/// Return None on invalid input, incomplete coverage or a break inside the path.
/// A positive bias means a constant 1500 m/s overestimates the vertical distance.
pub fn vertical(
  samples : Array[Sample],
  top_m : Double,
  bottom_m : Double,
) -> Transit? {
  guard valid(samples) &&
    top_m >= samples[0].depth_m &&
    bottom_m > top_m &&
    bottom_m <= samples[samples.length() - 1].depth_m else {
    return None
  }
  let mut t = 0.0
  for i in 1..<samples.length() {
    let a = samples[i - 1]
    let b = samples[i]
    if b.depth_m <= top_m || a.depth_m >= bottom_m {
      continue
    }
    let dz = b.depth_m - a.depth_m
    if b.level - a.level != 1 || dz > 100.0 {
      return None
    }
    let lo = if a.depth_m < top_m { top_m } else { a.depth_m }
    let hi = if b.depth_m > bottom_m { bottom_m } else { b.depth_m }
    let c0 = a.speed_m_s + (b.speed_m_s - a.speed_m_s) * ((lo - a.depth_m) / dz)
    let c1 = a.speed_m_s + (b.speed_m_s - a.speed_m_s) * ((hi - a.depth_m) / dz)
    t += segment(hi - lo, c0, c1)
  }
  guard t > 0.0 else { return None }
  let h = bottom_m - top_m
  Some({
    one_way_s: t,
    two_way_s: 2.0 * t,
    effective_speed_m_s: h / t,
    bias_at_1500_m: 1500.0 * t - h,
  })
}
