///|
/// Perspective camera in Earth-centred metres, looking along direction.
/// The height interval covers all surface samples. The sphere at the
/// minimum height must be opaque for the horizon test to be conservative.
pub(all) struct Camera {
  origin_m : Vec
  direction : Vec
  up : Vec
  fov_y_deg : Double
  width : Int32
  height : Int32
  near_m : Double
  far_m : Double
  min_m : Double
  max_m : Double
}

///|
priv struct ViewVolume {
  axis : Vec
  radius : Double
  inner : Double
  outer : Double
  focal : Double
  near : Double
  horizon : Double
  planes : Array[(Vec, Double)]
}

///|
fn Camera::volume(self : Camera) -> ViewVolume raise {
  guard self.width >= 1 &&
    self.width <= 32768 &&
    self.height >= 1 &&
    self.height <= 32768 &&
    self.fov_y_deg >= 1 &&
    self.fov_y_deg <= 175 &&
    self.near_m >= 0.01 &&
    self.far_m > self.near_m &&
    self.far_m <= 2.0e9 &&
    self.min_m >= -12000 &&
    self.min_m <= self.max_m &&
    self.max_m <= 10000 else {
    fail("Invalid projection or height interval.")
  }
  let f = Ray::new(self.origin_m, self.direction).unit
  let up = Ray::new(self.origin_m, self.up).unit
  let cross = f.cross(up)
  let length = cross.dot(cross).sqrt()
  let radius = self.origin_m.dot(self.origin_m).sqrt()
  let inner = @globe.RADIUS_M + self.min_m
  let outer = @globe.RADIUS_M + self.max_m
  guard length > 1.0e-8 && radius > inner else {
    fail(
      "Expected an exterior camera and independent direction and up vectors.",
    )
  }
  let right = cross.scale(1.0 / length)
  let vertical = right.cross(f)
  let tan_y = @math.tan(self.fov_y_deg * @math.PI / 360.0)
  let tan_x = tan_y * self.width.to_double() / self.height.to_double()
  // The interior of each plane is dot(normal,point) >= offset.
  let planes = [
    (f, f.dot(self.origin_m) + self.near_m),
    (f.scale(-1), -f.dot(self.origin_m) - self.far_m),
  ]
  for (side, slope) in [(right, tan_x), (vertical, tan_y)] {
    for sign in [-1.0, 1.0] {
      let n = f
        .scale(slope)
        .offset(side, sign)
        .scale(1.0 / @math.hypot(1.0, slope))
      planes.push((n, n.dot(self.origin_m)))
    }
  }
  // A limiting sight line grazes the inner sphere. Allow the camera
  // and the highest terrain each their full angle to that tangent.
  let horizon = @math.acos(inner / radius) + @math.acos(inner / outer)
  {
    axis: self.origin_m.scale(1.0 / radius),
    radius,
    inner,
    outer,
    focal: self.height.to_double() / (2.0 * tan_y),
    near: self.near_m,
    horizon: @math.cos(horizon),
    planes,
  }
}

///|
priv struct Cap {
  axis : Vec
  cosine : Double
  sine : Double
}

///|
/// Every point of this tile lies inside the cap. At fixed latitude the
/// largest separation uses a longitude edge. There the dot product with
/// the centre is minimized at one of the two latitude endpoints. Use the
/// haversine of that farther corner to avoid cancellation on fine tiles.
fn Tile::cap(self : Tile) -> Cap {
  let d = self.span()
  let lon = (self.x.to_double() + 0.5) * d - 180
  let lat = (self.y.to_double() + 0.5) * d - 90
  let center = @globe.project(lon, lat, 0).unwrap()
  let axis : Vec = { x: center.x_m, y: center.y_m, z: center.z_m, }
  let phi = lat * @math.PI / 180.0
  let half = d * @math.PI / 360.0
  let t = @math.sin(half * 0.5)
  let h = t * t * (1.0 + @math.cos(phi) * @math.cos(phi.abs() - half))
  {
    axis: axis.scale(1.0 / @globe.RADIUS_M),
    cosine: 1.0 - 2.0 * h,
    sine: 2.0 * (h * (1.0 - h)).sqrt(),
  }
}

///|
/// Maximum dot product with a unit vector over this spherical cap.
fn Cap::support(self : Cap, n : Vec) -> Double {
  let d = n.dot(self.axis)
  if d >= self.cosine {
    return 1.0
  }
  let p = n.cross(self.axis)
  (d * self.cosine + p.dot(p).sqrt() * self.sine).min(1.0)
}

///|
priv enum Visibility {
  BehindHorizon
  OutsideFrustum
  Candidate(Double)
}

///|
fn ViewVolume::classify(self : ViewVolume, tile : Tile) -> Visibility {
  let cap = tile.cap()
  let cosine = cap.support(self.axis)
  if cosine < self.horizon - 1.0e-12 {
    return BehindHorizon
  }
  for (n, offset) in self.planes {
    let u = cap.support(n)
    let reach = if u >= 0 { self.outer * u } else { self.inner * u }
    if reach < offset - 1.0e-5 {
      return OutsideFrustum
    }
  }
  // Resolution heuristic, not a projected bounding rectangle. Use the
  // distance to the closest possible point of the bounded radial shell.
  let r = (self.radius * cosine).min(self.outer).max(self.inner)
  let dr = self.radius - r
  let distance = (dr * dr + 2.0 * r * self.radius * (1.0 - cosine)).sqrt()
  Candidate(2.0 * self.outer * cap.sine * self.focal / distance.max(self.near))
}
