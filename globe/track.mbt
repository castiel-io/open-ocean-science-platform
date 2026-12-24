///|
/// Source-relative surface range and travel time from the acoustic model.
/// The point retains the model's positive-down depth.
pub(all) struct Vertex {
  point : Point
  range_m : Double
  time_s : Double
}

///|
/// A stop at the observation edge or a gap is not a reflection.
pub(all) struct Branch {
  vertices : Array[Vertex]
  endpoint : Vertex
  stop : @acoustics.RayStop
}

///|
/// Both branches leave the same source. A cycle exists only when both
/// branches turn. Its range measures horizontal travel, not displacement
/// from the source at the end of a reflected path.
pub(all) struct Track {
  source_level : Int32
  critical_speed_m_s : Double
  upper : Branch
  lower : Branch
  cycle : @acoustics.RayCycle?
}

///|
fn Course::branch(
  self : Course,
  src : @acoustics.RayBranch,
  source_depth : Double,
  upward : Bool,
) -> Branch? {
  let points = src.vertices
  guard !points.is_empty() &&
    points[0].range_m == 0 &&
    points[0].time_s == 0 &&
    points[0].depth_m == source_depth else {
    return None
  }
  let last = points[points.length() - 1]
  guard last.depth_m == src.endpoint.depth_m &&
    last.range_m == src.endpoint.range_m &&
    last.time_s == src.endpoint.time_s else {
    return None
  }
  if points.length() == 1 && (src.stop is Turn || src.stop is Contact) {
    return None
  }
  let vertices : Array[Vertex] = []
  for i, v in points {
    if i > 0 {
      let prev = points[i - 1]
      let dz = if upward {
        prev.depth_m - v.depth_m
      } else {
        v.depth_m - prev.depth_m
      }
      guard dz > 0 &&
        dz <= 100 &&
        v.range_m > prev.range_m &&
        v.time_s > prev.time_s &&
        !v.time_s.is_inf() else {
        return None
      }
    }
    guard self.at(v.range_m, v.depth_m) is Some(point) else { return None }
    vertices.push({ point, range_m: v.range_m, time_s: v.time_s, })
  }
  Some({ vertices, endpoint: vertices[vertices.length() - 1], stop: src.stop, })
}

///|
/// Map a local, horizontally uniform sound-speed profile to a constant-radius
/// sphere. Both branches use the same initial surface bearing in degrees
/// clockwise from north. Evaluate each cumulative range from the source.
/// Range is limited to one circumference. Depth is applied radially with
/// no vertical exaggeration. This mapping does not recompute refraction
/// for Earth's curvature, infer bathymetry, or extend a terminated ray.
pub fn rays(
  lon : Double,
  lat : Double,
  bearing_deg : Double,
  pair : @acoustics.RayPair,
) -> Track? {
  let src = pair.source
  guard src.level >= 0 &&
    src.speed_m_s >= 1200 &&
    src.speed_m_s <= 1900 &&
    pair.critical_speed_m_s > src.speed_m_s &&
    !pair.critical_speed_m_s.is_inf() &&
    course(lon, lat, bearing_deg) is Some(path) &&
    path.branch(pair.upper, src.depth_m, true) is Some(upper) &&
    path.branch(pair.lower, src.depth_m, false) is Some(lower) else {
    return None
  }
  let turns = upper.stop is Turn && lower.stop is Turn
  match pair.cycle {
    None => if turns { return None }
    Some(cycle) => {
      let range_m = 2.0 * (upper.endpoint.range_m + lower.endpoint.range_m)
      let time_s = 2.0 * (upper.endpoint.time_s + lower.endpoint.time_s)
      guard turns &&
        !time_s.is_inf() &&
        (cycle.range_m - range_m).abs() <= 1.0e-12 * range_m &&
        (cycle.time_s - time_s).abs() <= 1.0e-12 * time_s else {
        return None
      }
    }
  }
  Some({
    source_level: src.level,
    critical_speed_m_s: pair.critical_speed_m_s,
    upper,
    lower,
    cycle: pair.cycle,
  })
}
