///|
/// Depth increases downward. Range and time accumulate from the source.
/// Between vertices the ray follows the local linear sound speed gradient.
pub(all) struct RayVertex {
  depth_m : Double
  range_m : Double
  time_s : Double
}

///|
/// Only an interior crossing of the critical speed confirms a turn.
/// A value at the critical speed on a sample alone is marked Contact.
pub(all) enum RayStop {
  Turn
  Edge
  Gap
  Contact
}

///|
pub(all) struct RayBranch {
  vertices : Array[RayVertex]
  endpoint : RayVertex
  stop : RayStop
}

///|
/// Horizontal distance and time until the ray crosses its source depth
/// again with the initial direction. This is not a return to the source.
pub(all) struct RayCycle {
  range_m : Double
  time_s : Double
}

///|
pub(all) struct RayPair {
  source : Sample
  critical_speed_m_s : Double
  upper : RayBranch
  lower : RayBranch
  cycle : RayCycle?
}

// Snell invariant: cos(grazing angle)/c = 1/critical. Integrate dx and dt
// analytically for a linear sound speed segment. The rationalized forms
// remain finite at an interior turn and in the constant-speed limit.

///|
fn ray_segment(
  a : Double,
  b : Double,
  dz : Double,
  critical : Double,
) -> (Double, Double) {
  let u = ((critical - a) * (critical + a)).sqrt() / critical
  let v = ((critical - b) * (critical + b)).sqrt() / critical
  let h = (a + b) / (critical * (u + v))
  let q = h / (critical * (1.0 - u * v))
  // Even expansion of atanh(x)/x. Starting at the minimum speed ensures
  // |x| <= sin(10 degrees), including x = 0 for uniform layers.
  let x = (b - a) * q
  let mut f = 0.0
  for j in 0..<14 {
    f = 1.0 / (27 - 2 * j).to_double() + x * x * f
  }
  (dz * h, dz * q * f)
}

///|
fn ray_branch(
  samples : Array[Sample],
  origin : Int32,
  step : Int32,
  critical : Double,
) -> RayBranch? {
  let mut endpoint : RayVertex = {
    depth_m: samples[origin].depth_m,
    range_m: 0.0,
    time_s: 0.0,
  }
  let vertices = [endpoint]
  let mut stop : RayStop = Edge
  let mut i = origin
  while i + step >= 0 && i + step < samples.length() {
    let a = samples[i]
    let b = samples[i + step]
    let delta = b.depth_m - a.depth_m
    if b.level - a.level != step || delta.abs() > 100.0 {
      stop = Gap
      break
    }
    // Resolve near-equality consistently across floating-point backends.
    let contact = (b.speed_m_s - critical).abs() <= 2.0e-15 * critical
    let turn = !contact && b.speed_m_s > critical
    let speed = if turn || contact { critical } else { b.speed_m_s }
    let depth_m = if turn {
      a.depth_m +
      delta * ((critical - a.speed_m_s) / (b.speed_m_s - a.speed_m_s))
    } else {
      b.depth_m
    }
    let dz = (depth_m - a.depth_m).abs()
    guard dz > 0.0 && (!turn || dz < delta.abs()) else { return None }
    let (dx, dt) = ray_segment(a.speed_m_s, speed, dz, critical)
    let range_m = endpoint.range_m + dx
    let time_s = endpoint.time_s + dt
    guard range_m > endpoint.range_m && time_s > endpoint.time_s else {
      return None
    }
    endpoint = { depth_m, range_m, time_s, }
    vertices.push(endpoint)
    if turn || contact {
      stop = if turn { Turn } else { Contact }
      break
    }
    i += step
  }
  Some({ vertices, endpoint, stop, })
}

///|
/// Trace upward and downward rays from the shallowest sampled minimum.
/// angle_deg is the positive magnitude from horizontal, in [0.1, 10].
/// Assume a stationary, horizontally uniform ocean with linear segments.
/// Never cross skipped levels or intervals over 100 m. No surface or
/// bottom reflections are implied. Invalid inputs return None.
pub fn rays(samples : Array[Sample], angle_deg : Double) -> RayPair? {
  guard angle_deg >= 0.1 && angle_deg <= 10.0 else { return None }
  guard minimum(samples) is Some(source) else { return None }
  let mut origin = 0
  while samples[origin].level != source.level {
    origin += 1
  }
  let critical_speed_m_s = source.speed_m_s /
    @math.cos(angle_deg * (3.141592653589793 / 180.0))
  guard ray_branch(samples, origin, -1, critical_speed_m_s) is Some(upper) else {
    return None
  }
  guard ray_branch(samples, origin, 1, critical_speed_m_s) is Some(lower) else {
    return None
  }
  let cycle : RayCycle? = if upper.stop is Turn && lower.stop is Turn {
    Some({
      range_m: 2.0 * (upper.endpoint.range_m + lower.endpoint.range_m),
      time_s: 2.0 * (upper.endpoint.time_s + lower.endpoint.time_s),
    })
  } else {
    None
  }
  Some({ source, critical_speed_m_s, upper, lower, cycle, })
}
