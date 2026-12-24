///|
/// Horizontal distance along the ray's bearing and water depth, both in metres.
/// Use None for missing bathymetry. Depth is positive down from sea level.
pub(all) struct BottomPoint {
  range_m : Double
  depth_m : Double?
}

///|
pub(all) enum BottomStop {
  Reflection
  Grazing
  Corner
  Uncovered
  FreeEnd(RayStop)
}

///|
/// Angles are in degrees from the positive horizontal axis, positive down.
/// Only a regular intersection has a unique specular reflection direction.
/// Segment numbers are zero-based, using the incoming segment at a knot.
pub(all) struct BottomPath {
  stop : BottomStop
  endpoint : RayVertex
  segment : Int32?
  incident_deg : Double?
  reflected_deg : Double?
}

///|
pub(all) struct BottomPair {
  source : Sample
  upper : BottomPath
  lower : BottomPath
}

///|
/// With cos(theta) = c / critical, sin(theta) varies linearly with
/// horizontal range in each constant-gradient layer, even near a turn.
priv struct Arc {
  a : RayVertex
  b : RayVertex
  start : Double
  finish : Double
  critical : Double
}

///|
fn Arc::sine(self : Arc, x : Double) -> Double {
  let fraction = (x - self.a.range_m) / (self.b.range_m - self.a.range_m)
  self.start * (1 - fraction) + self.finish * fraction
}

///|
/// Rationalized circular arc. This also covers a constant sound speed.
fn Arc::depth(self : Arc, x : Double) -> Double {
  if x == self.b.range_m {
    return self.b.depth_m
  }
  let u = self.start
  let v = self.sine(x)
  let slope = (u + v) / ((1.0 - u * u).sqrt() + (1.0 - v * v).sqrt())
  self.a.depth_m + (x - self.a.range_m) * slope
}

///|
fn Arc::point(self : Arc, x : Double) -> RayVertex {
  if x == self.b.range_m {
    return self.b
  }
  {
    range_m: x,
    depth_m: self.depth(x),
    time_s: self.a.time_s +
    arc_duration(x - self.a.range_m, self.start, self.sine(x), self.critical),
  }
}

///|
/// Integrate dt/dx = 1 / (critical * (1 - sin(theta)^2)).
fn arc_duration(
  dx : Double,
  u : Double,
  v : Double,
  critical : Double,
) -> Double {
  let q = (v - u) / (1 - u * v)
  let factor = if q.abs() < 1.0e-8 { 1.0 } else { @math.atanh(q) / q }
  dx * factor / (critical * (1 - u * v))
}

///|
priv struct Facet {
  x : Double
  z : Double
  right : Double
  slope : Double
}

///|
/// Bound rounding of decimal range endpoints before differencing them.
fn range_slack(right : Double) -> Double {
  right * 3.0e-16
}

///|
fn facet(bed : Array[BottomPoint], i : Int32) -> Facet? {
  guard i + 1 < bed.length() else { return None }
  let a = bed[i]
  let b = bed[i + 1]
  let dx = b.range_m - a.range_m
  guard dx <= 5000 + range_slack(b.range_m) &&
    a.depth_m is Some(z) &&
    b.depth_m is Some(q) else {
    return None
  }
  Some({ x: a.range_m, z, right: b.range_m, slope: (q - z) / dx, })
}

///|
/// The ray minus the linear bottom has at most one interior extremum.
/// For a concave arc, test the maximum first so a close pair of crossings
/// or a single grazing contact between two submerged endpoints is retained.
fn Arc::contact(self : Arc, f : Facet) -> Double? {
  let left = self.a.range_m.max(f.x)
  let right = self.b.range_m.min(f.right)
  fn delta(x : Double) -> Double {
    self.depth(x) - (f.z + (x - f.x) * f.slope)
  }
  let mut high = right
  if self.start > self.finish {
    let target = f.slope / @math.hypot(1.0, f.slope)
    if target < self.sine(left) && target > self.sine(right) {
      let k = (self.start - target) / (self.start - self.finish)
      high = (self.a.range_m + (self.b.range_m - self.a.range_m) * k)
        .max(left)
        .min(right)
    }
  }
  let peak = delta(high)
  if peak < -1.0e-9 {
    return None
  }
  if peak.abs() <= 1.0e-9 {
    return Some(high)
  }
  let mut low = left
  for _ in 0..<60 {
    let mid = (low + high) * 0.5
    if delta(mid) >= 0 {
      high = mid
    } else {
      low = mid
    }
  }
  Some(high)
}

///|
fn Arc::hit(
  self : Arc,
  x : Double,
  f : Facet,
  bed : Array[BottomPoint],
  j : Int32,
) -> BottomPath {
  let angle = @math.asin(self.sine(x))
  let tangent = @math.atan(f.slope)
  let stop : BottomStop = if x == f.right &&
    facet(bed, j + 1) is Some(next) &&
    (@math.atan(next.slope) - tangent).abs() > 1.0e-10 {
    Corner
  } else if (angle - tangent).abs() <= 1.0e-10 {
    Grazing
  } else {
    Reflection
  }
  let deg = 180.0 / @math.PI
  let reflected_deg = if stop is Reflection {
    let out = 2.0 * tangent - angle
    Some(@math.atan2(@math.sin(out), @math.cos(out)) * deg)
  } else {
    None
  }
  {
    stop,
    endpoint: self.point(x),
    segment: Some(j),
    incident_deg: Some(angle * deg),
    reflected_deg,
  }
}

///|
fn halt(stop : BottomStop, endpoint : RayVertex) -> BottomPath {
  { stop, endpoint, segment: None, incident_deg: None, reflected_deg: None, }
}

///|
/// Merge monotonically increasing arc and bottom ranges. A missing segment
/// ends coverage immediately. Neither the sound nor the bottom is extended.
fn constrain(
  branch : RayBranch,
  samples : Array[Sample],
  origin : Int32,
  step : Int32,
  critical : Double,
  bed : Array[BottomPoint],
) -> BottomPath {
  if bed[0].range_m > 0 || bed[0].depth_m is None {
    return halt(Uncovered, branch.vertices[0])
  }
  fn signed_sine(speed : Double) -> Double {
    step.to_double() *
    ((critical - speed) * (critical + speed)).sqrt() /
    critical
  }
  let mut start = signed_sine(samples[origin].speed_m_s)
  let mut j = 0
  for i in 1..<branch.vertices.length() {
    let finish = if i + 1 == branch.vertices.length() &&
      (branch.stop is Turn || branch.stop is Contact) {
      0.0
    } else {
      signed_sine(samples[origin + i * step].speed_m_s)
    }
    let arc : Arc = {
      a: branch.vertices[i - 1],
      b: branch.vertices[i],
      start,
      finish,
      critical,
    }
    while true {
      guard facet(bed, j) is Some(f) else {
        return halt(Uncovered, arc.point(bed[j].range_m))
      }
      if arc.contact(f) is Some(x) {
        return arc.hit(x, f, bed, j)
      }
      if f.right <= arc.b.range_m {
        j += 1
      }
      if f.right >= arc.b.range_m {
        break
      }
    }
    start = finish
  }
  halt(FreeEnd(branch.stop), branch.endpoint)
}

///|
/// Trace both launch directions to the first intersection with a piecewise
/// linear seabed or the end of coverage. Model a local vertical plane with
/// horizontally uniform sound speed. Stop at the first turn or critical sample.
/// Missing bottom values, missing origin or intervals over 5 km terminate
/// coverage. The source must be above any known bottom. The 100 km input
/// bound is a numerical limit, not an accuracy guarantee for flat geometry.
pub fn trace_bottom(
  samples : Array[Sample],
  angle_deg : Double,
  bed : Array[BottomPoint],
) -> BottomPair? {
  guard bed.length() >= 2 && bed.length() <= 65536 && samples.length() <= 65536 else {
    return None
  }
  for i, p in bed {
    guard p.range_m >= 0 &&
      p.range_m <= 100000 &&
      (
        i == 0 ||
        p.range_m - bed[i - 1].range_m >= 0.001 - range_slack(p.range_m)
      ) else {
      return None
    }
    if p.depth_m is Some(z) {
      guard z > 0 && z <= 12000 else { return None }
    }
  }
  guard rays(samples, angle_deg) is Some(pair) else { return None }
  if bed[0].range_m == 0 &&
    bed[0].depth_m is Some(z) &&
    z <= pair.source.depth_m {
    return None
  }
  let mut origin = 0
  while samples[origin].level != pair.source.level {
    origin += 1
  }
  let critical = pair.critical_speed_m_s
  Some({
    source: pair.source,
    upper: constrain(pair.upper, samples, origin, -1, critical, bed),
    lower: constrain(pair.lower, samples, origin, 1, critical, bed),
  })
}
