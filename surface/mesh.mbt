///|
/// Cartesian vector, using the same axes and origin as the globe package.
pub(all) struct Vec {
  x : Double
  y : Double
  z : Double
}

///|
fn Vec::dot(a : Vec, b : Vec) -> Double {
  a.x * b.x + a.y * b.y + a.z * b.z
}

///|
fn Vec::cross(a : Vec, b : Vec) -> Vec {
  {
    x: a.y * b.z - a.z * b.y,
    y: a.z * b.x - a.x * b.z,
    z: a.x * b.y - a.y * b.x,
  }
}

///|
fn Vec::offset(a : Vec, b : Vec, k : Double) -> Vec {
  { x: a.x + k * b.x, y: a.y + k * b.y, z: a.z + k * b.z, }
}

///|
fn Vec::scale(a : Vec, k : Double) -> Vec {
  { x: a.x * k, y: a.y * k, z: a.z * k, }
}

///|
fn Vec::array(self : Vec) -> Json {
  Json([self.x, self.y, self.z])
}

///|
/// Surface vertices in metres with no exaggeration. Samples are in
/// row-major order from the southwest. -1 indicates a missing node.
/// Pole replicas share a vertex. Faces index vertices, not samples.
pub struct Mesh {
  vertices_m : Array[Vec]
  sample_indices : Array[Int32]
  triangles : Array[(Int32, Int32, Int32)]
}

///|
fn node(lon : Double, lat : Double, elevation : Double) -> Vec raise {
  guard elevation >= -12000 &&
    elevation <= 10000 &&
    @globe.project(lon, lat, 0) is Some(p) else {
    fail("Invalid terrain vertex.")
  }
  let k = 1.0 + elevation / @globe.RADIUS_M
  { x: p.x_m * k, y: p.y_m * k, z: p.z_m * k, }
}

///|
/// Snap odd nodes on a fine tile's boundary to the coarser neighbor's
/// straight triangle edges. Both tiles must use the same sample count,
/// and even nodes must already agree. Do not span missing endpoints.
fn Mesh::snap(self : Mesh, start : Int32, step : Int32, n : Int32) -> Unit {
  let map = self.sample_indices
  for i = 1; i < n - 1; i = i + 2 {
    let k = start + i * step
    let (a, b, c) = (map[k - step], map[k], map[k + step])
    if a < 0 || c < 0 {
      map[k] = -1
    } else if b >= 0 {
      self.vertices_m[b] = self.vertices_m[a]
        .offset(self.vertices_m[c], 1)
        .scale(0.5)
    }
  }
}

///|
fn build(
  n : Int32,
  coords : (Int32, Int32) -> (Double, Double),
  heights : Array[Double?],
  stitch : Array[String],
) -> Mesh raise {
  guard n >= 2 && n <= 65 && heights.length() == n * n else {
    fail("Invalid mesh size.")
  }
  let m : Mesh = { vertices_m: [], sample_indices: [], triangles: [], }
  for k, h in heights {
    let (lon, lat) = coords(k % n, k / n)
    if lat.abs() == 90 && k % n != 0 {
      guard h == heights[k - 1] else { fail("Inconsistent pole samples.") }
      m.sample_indices.push(m.sample_indices[k - 1])
    } else if h is Some(z) {
      m.sample_indices.push(m.vertices_m.length())
      m.vertices_m.push(node(lon, lat, z))
    } else {
      m.sample_indices.push(-1)
    }
  }
  for side in stitch {
    match side {
      "west" => m.snap(0, n, n)
      "east" => m.snap(n - 1, n, n)
      "south" => m.snap(0, 1, n)
      "north" => m.snap(n * (n - 1), 1, n)
      _ => fail("Invalid edge.")
    }
  }
  let indices = m.sample_indices
  for j in 0..<(n - 1) {
    for i in 0..<(n - 1) {
      let k = n * j + i
      let (a, b, c, d) = (
        indices[k],
        indices[k + 1],
        indices[k + n],
        indices[k + n + 1],
      )
      if a < 0 || b < 0 || c < 0 || d < 0 {
        continue
      }
      if a != b {
        m.triangles.push((a, b, d))
      }
      if c != d {
        m.triangles.push((a, d, c))
      }
    }
  }
  m
}

///|
/// n by n regular height samples in metres. A null sample removes all
/// adjacent cells. "stitch" names edges bordering a tile one level coarser.
pub fn Tile::mesh(
  self : Tile,
  n : Int32,
  heights_m : Array[Double?],
  stitch~ : Array[String] = [],
) -> Mesh raise {
  if !stitch.is_empty() {
    guard self.level > 0 && n % 2 == 1 && stitch.length() <= 4 else {
      fail("Stitching requires a fine tile with an odd sample count.")
    }
    for i, side in stitch {
      let valid = match side {
        "west" => self.x % 2 == 0
        "east" => self.x % 2 == 1
        "south" => self.y % 2 == 0 && self.y > 0
        "north" => self.y % 2 == 1 && self.y + 1 < 2 << self.level
        _ => false
      }
      guard valid && !stitch[:i].contains(side) else {
        fail("Invalid coarse neighbor.")
      }
    }
  }
  let d = self.span()
  build(
    n,
    (i, j) => {
      let lon = (self.x.to_double() + i.to_double() / (n - 1).to_double()) * d -
        180
      let lat = (self.y.to_double() + j.to_double() / (n - 1).to_double()) * d -
        90
      (lon, lat)
    },
    heights_m,
    stitch,
  )
}

///|
/// Triangulate the nine validated nearest-neighbor nodes, not the tenth
/// sample at the observation position.
pub fn etopo(text : String, lon : Double, lat : Double) -> Mesh raise {
  let samples = @terrain.etopo1(text, lon, lat).elevations_m()
  let points = @terrain.etopo1_points(lon, lat)
  build(
    3,
    (i, j) => {
      let p = points[j * 3 + i]
      (p.lon, p.lat)
    },
    samples.map(v => Some(v)),
    [],
  )
}
