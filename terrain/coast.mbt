///|
/// Degrees east and north. Longitudes range from -180 through 180.
pub(all) struct Point {
  lon : Double
  lat : Double
}

///|
/// The segment index is zero-based across all parts, skipping repeated points.
pub struct Nearest {
  distance_km : Double
  lon : Double
  lat : Double
  segment : Int32
}

///|
const RAD : Double = @math.PI / 180.0

///|
const MAX_POINTS : Int32 = 500000

///|
priv struct Vector {
  x : Double
  y : Double
  z : Double
}

///|
fn Vector::dot(a : Vector, b : Vector) -> Double {
  a.x * b.x + a.y * b.y + a.z * b.z
}

///|
fn Vector::cross(a : Vector, b : Vector) -> Vector {
  {
    x: a.y * b.z - a.z * b.y,
    y: a.z * b.x - a.x * b.z,
    z: a.x * b.y - a.y * b.x,
  }
}

///|
fn Vector::norm(self : Vector) -> Double {
  self.dot(self).sqrt()
}

///|
fn Vector::divide(self : Vector, d : Double) -> Vector {
  { x: self.x / d, y: self.y / d, z: self.z / d, }
}

///|
fn Point::validate(self : Point) -> Unit raise {
  guard self.lon.abs() <= 180 && self.lat.abs() <= 90 else {
    fail("invalid geographic position")
  }
}

///|
fn Point::unit(self : Point) -> Vector raise {
  self.validate()
  if self.lat.abs() == 90 {
    return { x: 0, y: 0, z: self.lat / 90.0, }
  }
  let lon = self.lon * RAD
  let lat = self.lat * RAD
  let r = @math.cos(lat)
  {
    x: r * @math.cos(lon),
    y: if self.lon.abs() == 180 {
      0.0
    } else {
      r * @math.sin(lon)
    },
    z: @math.sin(lat),
  }
}

///|
priv struct Arc {
  a : Vector
  b : Vector
  normal : Vector
}

///|
/// Independent polylines on a sphere of radius 6371 km. The source determines
/// resolution and coverage. No land mask or inside/outside test is inferred.
pub struct Coastline {
  priv arcs : Array[Arc]
}

///|
fn append_part(arcs : Array[Arc], part : Array[Point]) -> Unit raise {
  guard part.length() >= 2 else { fail("polyline needs two or more points") }
  let count = arcs.length()
  let mut a = part[0].unit()
  for i in 1..<part.length() {
    let b = part[i].unit()
    let axis = a.cross(b)
    let n = axis.norm()
    if n <= 1.0e-14 {
      guard a.dot(b) > 0 else { fail("ambiguous antipodal segment") }
      continue
    }
    arcs.push({ a, b, normal: axis.divide(n), })
    a = b
  }
  guard arcs.length() > count else { fail("zero-length polyline") }
}

///|
/// Join consecutive vertices within each part by the shorter great-circle arc.
pub fn Coastline::new(parts : Array[Array[Point]]) -> Coastline raise {
  guard !parts.is_empty() else { fail("empty coastline") }
  let arcs = []
  let mut left = MAX_POINTS
  for part in parts {
    guard part.length() <= left else { fail("too many vertices") }
    left -= part.length()
    append_part(arcs, part)
  }
  { arcs, }
}

///|
pub fn Coastline::segments(self : Coastline) -> Int32 {
  self.arcs.length()
}

///|
fn Arc::closest(self : Arc, q : Vector) -> Vector {
  let n = self.normal
  // The signs at both endpoint tangents determine whether the orthogonal
  // projection lies on the finite arc. At its pole every point is equidistant.
  if n.cross(self.a).dot(q) > 0 && self.b.cross(n).dot(q) > 0 {
    let d = q.dot(n)
    let projection : Vector = {
      x: q.x - d * n.x,
      y: q.y - d * n.y,
      z: q.z - d * n.z,
    }
    let length = projection.norm()
    if length > 1.0e-14 {
      return projection.divide(length)
    }
  }
  if q.dot(self.a) >= q.dot(self.b) {
    self.a
  } else {
    self.b
  }
}

///|
/// Return the nearest point on the supplied linework. Distance is unsigned
/// and depends on the source scale. At a pole longitude is reported as zero.
pub fn Coastline::nearest(
  self : Coastline,
  lon : Double,
  lat : Double,
) -> Nearest raise {
  let point : Point = { lon, lat, }
  let q = point.unit()
  let mut best = 4.0
  let mut target = q
  let mut segment = 0
  for i, arc in self.arcs {
    let v = arc.closest(q)
    let angle = @math.atan2(q.cross(v).norm(), q.dot(v))
    if angle < best {
      best = angle
      target = v
      segment = i
    }
  }
  let radial = (target.x * target.x + target.y * target.y).sqrt()
  {
    distance_km: 6371.0 * best,
    lon: if radial <= 1.0e-14 {
      0.0
    } else {
      @math.atan2(target.y, target.x) / RAD
    },
    lat: @math.atan2(target.z, radial) / RAD,
    segment,
  }
}
