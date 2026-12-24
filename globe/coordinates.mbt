///|
/// Radius of the constant-radius sphere used for horizontal distances.
pub const RADIUS_M : Double = 6371000.0

///|
const RAD : Double = @math.PI / 180.0

///|
/// Right-handed, Earth-centred Cartesian metres. +X passes through the
/// equator at 0°, +Y through the equator at 90°E, +Z through the North Pole.
/// Longitude is east positive, latitude north positive, both in degrees.
/// Radius = RADIUS_M minus observed depth, with no vertical exaggeration.
pub(all) struct Point {
  lon : Double
  lat : Double
  depth_m : Double
  x_m : Double
  y_m : Double
  z_m : Double
}

///|
/// Return cosine and sine with exact cardinal directions.
fn axes(deg : Double) -> (Double, Double) {
  if deg == 0 || deg == 360 {
    (1.0, 0.0)
  } else if deg == 90 {
    (0.0, 1.0)
  } else if deg == -90 || deg == 270 {
    (0.0, -1.0)
  } else if deg.abs() == 180 {
    (-1.0, 0.0)
  } else {
    (@math.cos(deg * RAD), @math.sin(deg * RAD))
  }
}

///|
fn canonical(lon : Double, lat : Double) -> Double {
  if lat.abs() == 90 {
    0.0
  } else if lon >= 180 {
    -180.0
  } else {
    lon
  }
}

///|
/// Longitude -180..180°, latitude -90..90°, depth 0..12000 m positive down.
/// Canonical longitude is in [-180,180), with 0° at either pole.
pub fn project(lon : Double, lat : Double, depth_m : Double) -> Point? {
  guard lon.abs() <= 180 && lat.abs() <= 90 && depth_m >= 0 && depth_m <= 12000 else {
    return None
  }
  let (cl, sl) = axes(lon)
  let (cp, sp) = axes(lat)
  let radius = RADIUS_M - depth_m
  let xy = radius * cp
  Some({
    lon: canonical(lon, lat),
    lat,
    depth_m,
    x_m: xy * cl,
    y_m: xy * sl,
    z_m: radius * sp,
  })
}

///|
/// Invert an Earth-centred point in the supported ocean shell. Allow
/// 10 nanometres for rounding at the surface and at the depth limit.
pub fn inverse(x_m : Double, y_m : Double, z_m : Double) -> Point? {
  let bound = RADIUS_M + 1.0e-8
  guard x_m.abs() <= bound && y_m.abs() <= bound && z_m.abs() <= bound else {
    return None
  }
  let xy = @math.hypot(x_m, y_m)
  let d = RADIUS_M - @math.hypot(xy, z_m)
  guard d >= -1.0e-8 && d <= 12000.0 + 1.0e-8 else { return None }
  let depth_m = if d < 0 { 0.0 } else if d > 12000 { 12000.0 } else { d }
  let lat = @math.atan2(z_m, xy) / RAD
  let lon = canonical(@math.atan2(y_m, x_m) / RAD, lat)
  Some({ lon, lat, depth_m, x_m, y_m, z_m, })
}

///|
/// Unit vectors from the centre toward the source and along the initial
/// tangent, obtained by rotating the local north vector toward east.
priv struct Course {
  lon : Double
  lat : Double
  x : Double
  y : Double
  z : Double
  dx : Double
  dy : Double
  dz : Double
}

///|
fn course(lon : Double, lat : Double, bearing_deg : Double) -> Course? {
  guard lon.abs() <= 180 &&
    lat.abs() <= 90 &&
    bearing_deg >= 0 &&
    bearing_deg <= 360 else {
    return None
  }
  let (cl, sl) = axes(lon)
  let (cp, sp) = axes(lat)
  let (north, east) = axes(bearing_deg)
  Some({
    lon,
    lat,
    x: cp * cl,
    y: cp * sl,
    z: sp,
    dx: -sp * cl * north - sl * east,
    dy: -sp * sl * north + cl * east,
    dz: cp * north,
  })
}

///|
fn Course::at(self : Course, range_m : Double, depth_m : Double) -> Point? {
  guard range_m >= 0 && range_m <= 2.0 * @math.PI * RADIUS_M else {
    return None
  }
  if range_m == 0 || range_m == 2.0 * @math.PI * RADIUS_M {
    return project(self.lon, self.lat, depth_m)
  }
  let delta = range_m / RADIUS_M
  let c = @math.cos(delta)
  let s = @math.sin(delta)
  let x = self.x * c + self.dx * s
  let y = self.y * c + self.dy * s
  let z = self.z * c + self.dz * s
  let xy = @math.hypot(x, y)
  if xy <= 1.0e-15 {
    return project(0, if z > 0 { 90.0 } else { -90.0 }, depth_m)
  }
  project(@math.atan2(y, x) / RAD, @math.atan2(z, xy) / RAD, depth_m)
}

///|
/// Great-circle destination on the surface. Initial bearing is 0..360°
/// clockwise from local north. At a pole use the limiting north and east
/// along the supplied starting meridian. Range is surface arc length in
/// metres, from zero through one full circumference.
pub fn destination(
  lon : Double,
  lat : Double,
  bearing_deg : Double,
  range_m : Double,
) -> Point? {
  guard course(lon, lat, bearing_deg) is Some(path) else { return None }
  path.at(range_m, 0)
}

///|
/// Keep the original sampling index. The first point and the first point
/// after each gap start independent runs.
pub(all) struct Level {
  level : Int32
  point : Point
  connected_to_previous : Bool
}

///|
/// Project a vertical section at its sampling location. Do not join across
/// a skipped original level or a separation greater than 100 m.
pub fn profile(
  lon : Double,
  lat : Double,
  section : @seawater.Section,
) -> Array[Level]? {
  let result : Array[Level] = []
  for row in section.readings() {
    guard project(lon, lat, row.depth_m) is Some(point) else { return None }
    let connected_to_previous = if result.is_empty() {
      false
    } else {
      let prev = result[result.length() - 1]
      row.level - prev.level == 1 && row.depth_m - prev.point.depth_m <= 100
    }
    result.push({ level: row.level, point, connected_to_previous, })
  }
  Some(result)
}
