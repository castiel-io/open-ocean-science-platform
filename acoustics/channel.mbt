///|
pub(all) enum ChannelEventKind {
  RefractTurn
  SurfaceBounce
  BottomBounce
}

///|
pub(all) struct ChannelEvent {
  kind : ChannelEventKind
  point : RayVertex
  speed_m_s : Double
  incident_deg : Double
  outgoing_deg : Double
}

///|
pub(all) enum ChannelStop {
  RangeReached
  EventLimit
  ProfileEdge
  ProfileGap
  CriticalContact
}

///|
pub(all) struct ChannelPath {
  source : Sample
  critical_speed_m_s : Double
  events : Array[ChannelEvent]
  endpoint : RayVertex
  stop : ChannelStop
}

///|
/// A forward ray in a stationary, horizontally uniform, piecewise linear
/// sound speed profile. Launch at an original sample, positive angle down.
/// Reflect specularly on the planar boundaries z = 0 and z = water_m only
/// where covered by the profile. No attenuation, phase or extrapolation.
pub fn trace_channel(
  samples : Array[Sample],
  source_level : Int32,
  angle_deg : Double,
  water_m : Double,
  range_m : Double,
  max_events : Int32,
) -> ChannelPath? {
  guard samples.length() <= 65536 &&
    valid(samples) &&
    angle_deg.abs() >= 0.1 &&
    angle_deg.abs() <= 10 &&
    water_m > 0 &&
    water_m <= 12000 &&
    range_m >= 1 &&
    range_m <= 100000 &&
    max_events >= 1 &&
    max_events <= 64 else {
    return None
  }
  let mut i = 0
  while i < samples.length() && samples[i].level != source_level {
    i += 1
  }
  guard i < samples.length() else { return None }
  let source = samples[i]
  guard source.depth_m > 0 && source.depth_m < water_m else { return None }
  let critical = source.speed_m_s / @math.cos(angle_deg * (@math.PI / 180))
  let events = []
  fn finish(stop : ChannelStop, endpoint : RayVertex) -> ChannelPath? {
    Some({ source, critical_speed_m_s: critical, events, endpoint, stop, })
  }
  let mut step = if angle_deg > 0 { 1 } else { -1 }
  let mut p : RayVertex = { depth_m: source.depth_m, range_m: 0, time_s: 0, }
  while i + step >= 0 && i + step < samples.length() {
    let a = samples[i]
    let b = samples[i + step]
    let delta = b.depth_m - a.depth_m
    guard b.level - a.level == step && delta.abs() <= 100 else {
      return finish(ProfileGap, p)
    }
    // Clip to the physical boundary before deciding whether the critical
    // speed is reached. The deeper sample may lie below the bottom.
    let z = b.depth_m.min(water_m)
    let c = if z == b.depth_m {
      b.speed_m_s
    } else {
      a.speed_m_s + (b.speed_m_s - a.speed_m_s) * ((z - a.depth_m) / delta)
    }
    let contact = (c - critical).abs() <= 2.0e-15 * critical
    let turn = !contact && c > critical
    let speed = if turn || contact { critical } else { c }
    let depth_m = if turn {
      a.depth_m +
      (z - a.depth_m) * ((critical - a.speed_m_s) / (c - a.speed_m_s))
    } else {
      z
    }
    let dz = (depth_m - a.depth_m).abs()
    guard dz > 0 && (!turn || dz < (z - a.depth_m).abs()) else { return None }
    // cos(theta) = c / critical. Rationalize the difference of the
    // signed sines to avoid cancellation for weak gradients.
    let sign = step.to_double()
    let u = sign *
      ((critical - a.speed_m_s) * (critical + a.speed_m_s)).sqrt() /
      critical
    let v = sign * ((critical - speed) * (critical + speed)).sqrt() / critical
    let dx = dz * (a.speed_m_s + speed) / (critical * (u + v).abs())
    let dt = arc_duration(dx, u, v, critical)
    let q : RayVertex = {
      depth_m,
      range_m: p.range_m + dx,
      time_s: p.time_s + dt,
    }
    guard q.range_m > p.range_m && q.time_s > p.time_s else { return None }
    if q.range_m > range_m {
      let arc : Arc = { a: p, b: q, start: u, finish: v, critical, }
      return finish(RangeReached, arc.point(range_m))
    }
    if contact {
      return finish(CriticalContact, q)
    }
    if !turn && z > 0 && z < water_m {
      if q.range_m == range_m {
        return finish(RangeReached, q)
      }
      p = q
      i += step
      continue
    }
    let kind : ChannelEventKind = if turn {
      RefractTurn
    } else if z == 0 {
      SurfaceBounce
    } else {
      BottomBounce
    }
    let incident_deg = @math.asin(v) * (180 / @math.PI)
    events.push({
      kind,
      point: q,
      speed_m_s: speed,
      incident_deg,
      outgoing_deg: -incident_deg,
    })
    if q.range_m == range_m {
      return finish(RangeReached, q)
    }
    if events.length() >= max_events {
      return finish(EventLimit, q)
    }
    // Symmetry gives the segment back to the previous sample exactly,
    // even for a reflection or turn in the interior of a layer.
    let r : RayVertex = {
      depth_m: a.depth_m,
      range_m: q.range_m + dx,
      time_s: q.time_s + dt,
    }
    guard r.range_m > q.range_m && r.time_s > q.time_s else { return None }
    if r.range_m >= range_m {
      let arc : Arc = { a: q, b: r, start: -v, finish: -u, critical, }
      return finish(RangeReached, arc.point(range_m))
    }
    p = r
    step = -step
  }
  finish(ProfileEdge, p)
}
