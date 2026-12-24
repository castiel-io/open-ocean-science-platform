///|
/// Linear gravity wave in still water. The height is crest to trough.
pub(all) struct Wave {
  wavelength_m : Double
  phase_m_s : Double
  group_m_s : Double
  energy_j_m2 : Double
  flux_w_m : Double
}

///|
/// Solve y tanh(y) = h omega²/g for y = kh. Return None outside the
/// numerical envelope or for heights beyond the example's steepness limits.
pub fn solve(period_s : Double, depth_m : Double, height_m : Double) -> Wave? {
  guard period_s >= 0.5 &&
    period_s <= 3600.0 &&
    depth_m >= 0.05 &&
    depth_m <= 12000.0 &&
    height_m >= 0.0 &&
    height_m <= 0.1 * depth_m else {
    return None
  }
  let tau = 6.283185307179586
  let g = 9.80665
  let omega = tau / period_s
  let x = depth_m * omega * omega / g
  let mut y = x + x.sqrt()
  for _ in 0..<14 {
    let s = @math.tanh(y)
    let step = (y * s - x) / (s + y * (1.0 - s * s))
    y -= step
    if step.abs() <= 2.0e-15 * y {
      break
    }
  }
  guard (y * @math.tanh(y) - x).abs() <= 1.0e-12 * x else { return None }
  let length = tau * depth_m / y
  guard height_m <= 0.05 * length else { return None }
  let phase = length / period_s
  // Avoid overflow in deep water where the correction is below roundoff.
  let correction = if y > 25.0 { 0.0 } else { 2.0 * y / @math.sinh(2.0 * y) }
  let group = phase * (1.0 + correction) / 2.0
  let energy = 1025.0 * g * height_m * height_m / 8.0
  Some({
    wavelength_m: length,
    phase_m_s: phase,
    group_m_s: group,
    energy_j_m2: energy,
    flux_w_m: energy * group,
  })
}

///|
/// Conserve energy flux per metre of crest under normal incidence.
/// Stop if the local wave is outside the linear example's limits.
pub fn shoal(
  period_s : Double,
  height_m : Double,
  from_m : Double,
  to_m : Double,
) -> Double? {
  guard solve(period_s, from_m, height_m) is Some(start) else { return None }
  guard solve(period_s, to_m, 0.0) is Some(end) else { return None }
  let h = height_m * (start.group_m_s / end.group_m_s).sqrt()
  guard solve(period_s, to_m, h) is Some(_) else { return None }
  Some(h)
}
