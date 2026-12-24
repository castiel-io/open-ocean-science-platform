///|
/// Directions are normalized, so the returned range is in metres.
pub struct Ray {
  origin : Vec
  unit : Vec
}

///|
pub fn Ray::new(origin : Vec, direction : Vec) -> Ray raise {
  guard origin.x.abs() <= 1.0e9 &&
    origin.y.abs() <= 1.0e9 &&
    origin.z.abs() <= 1.0e9 &&
    direction.x.abs() <= 1.0e100 &&
    direction.y.abs() <= 1.0e100 &&
    direction.z.abs() <= 1.0e100 else {
    fail("Invalid ray.")
  }
  let length = direction.dot(direction).sqrt()
  guard length >= 1.0e-100 else { fail("Invalid direction.") }
  { origin, unit: direction.scale(1.0 / length), }
}

///|
/// Elevation is the radial height of the Cartesian intersection, including
/// the chord error of planar terrain faces. It is not a DEM interpolation.
pub struct Hit {
  point_m : Vec
  distance_m : Double
  lon : Double
  lat : Double
  elevation_m : Double
  face : Int32?
}

///|
fn intersection(point_m : Vec, distance_m : Double, face : Int32?) -> Hit {
  let p = point_m
  let r = @math.hypot(p.x, p.y)
  let x = @math.atan2(p.y, p.x) * 180.0 / @math.PI
  let lon = if r < 1.0e-7 { 0.0 } else if x >= 180 { -180.0 } else { x }
  {
    point_m,
    distance_m,
    lon,
    lat: @math.atan2(p.z, r) * 180.0 / @math.PI,
    elevation_m: @math.hypot(r, p.z) - @globe.RADIUS_M,
    face,
  }
}

///|
/// First nonnegative intersection, including a tangent or the exit for
/// an interior origin. The projected chord avoids subtracting large squares.
pub fn Ray::sphere(self : Ray) -> Hit? {
  let radius = @globe.RADIUS_M
  let along = -self.origin.dot(self.unit)
  let perp = self.origin.cross(self.unit)
  let h = perp.dot(perp).sqrt()
  guard h <= radius + 1.0e-8 else { return None }
  let half = ((radius - h).max(0.0) * (radius + h)).sqrt()
  let t = if along - half >= -1.0e-8 { along - half } else { along + half }
  guard t >= -1.0e-8 else { return None }
  let d = t.max(0.0)
  Some(intersection(self.origin.offset(self.unit, d), d, None))
}

///|
/// Intersect in a coordinate frame near the face. Reject parallel rays,
/// back faces and the far hemisphere even for steep terrain.
fn Ray::triangle(
  self : Ray,
  a : Vec,
  b : Vec,
  c : Vec,
) -> (Double, Double, Double)? {
  let ab = b.offset(a, -1)
  let ac = c.offset(a, -1)
  let normal = ab.cross(ac)
  let scale = normal.dot(normal)
  let denom = normal.dot(self.unit)
  guard denom < -1.0e-14 * scale.sqrt() else { return None }
  let relative = self.origin.offset(a, -1)
  let t = -relative.dot(normal) / denom
  guard t >= -1.0e-8 && self.origin.dot(self.unit) + t <= 1.0e-8 else {
    return None
  }
  let p = relative.offset(self.unit, t)
  let u = p.cross(ac).dot(normal) / scale
  let v = ab.cross(p).dot(normal) / scale
  guard u >= -1.0e-9 && v >= -1.0e-9 && u + v <= 1.0 + 1.0e-9 else {
    return None
  }
  Some((t.max(0.0), u, v))
}

///|
/// The nearest visible triangle in this patch. Use separately from sphere()
/// to allow picking submerged topography without the water surface hiding it.
pub fn Ray::terrain(self : Ray, mesh : Mesh) -> Hit? {
  let mut face = -1
  let mut distance = 1.0e100
  let points = mesh.vertices_m
  for i, (a, b, c) in mesh.triangles {
    guard a >= 0 &&
      b >= 0 &&
      c >= 0 &&
      a < points.length() &&
      b < points.length() &&
      c < points.length() else {
      return None
    }
    if self.triangle(points[a], points[b], points[c]) is Some((t, _, _)) &&
      t < distance {
      distance = t
      face = i
    }
  }
  guard face >= 0 else { return None }
  Some(
    intersection(self.origin.offset(self.unit, distance), distance, Some(face)),
  )
}
