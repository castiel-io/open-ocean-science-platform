///|
/// Geographic east and north components, positive eastward and northward.
pub(all) struct Vector {
  east_m_s : Double
  north_m_s : Double
}

///|
/// Grid in time, latitude, longitude order. Keep arrays private so that
/// subsequent samples cannot see edits to the caller's input buffers.
pub struct Field {
  west : Double
  south : Double
  dx : Double
  dy : Double
  nx : Int32
  ny : Int32
  periodic : Bool
  priv interval : Double
  priv times : Array[Double]
  priv cells : Array[Vector?]
}

///|
fn Vector::valid(self : Vector) -> Bool {
  self.east_m_s.abs() <= 20 && self.north_m_s.abs() <= 20
}

///|
/// Samples at nodes on a regular latitude/longitude grid. Supply increasing
/// times in seconds. A single frame describes a steady field. Periodic
/// longitude grids have no duplicate endpoint.
pub fn Field::new(
  west : Double,
  south : Double,
  dx : Double,
  dy : Double,
  nx : Int32,
  ny : Int32,
  times_s : Array[Double],
  cells : Array[Vector?],
  periodic~ : Bool = false,
) -> Field raise {
  guard west >= -180 &&
    west < 360 &&
    south >= -90 &&
    nx >= 2 &&
    ny >= 2 &&
    nx <= 4194304 / ny &&
    dx >= 0.00001 &&
    dy >= 0.00001 &&
    south + dy * (ny - 1).to_double() <= 90 &&
    !times_s.is_empty() &&
    times_s.length() <= 4194304 / (nx * ny) &&
    cells.length() == nx * ny * times_s.length() else {
    fail("Invalid current grid shape.")
  }
  if periodic {
    guard (dx * nx.to_double() - 360).abs() <= 1.0e-9 else {
      fail("Expected one longitude cycle.")
    }
  } else {
    guard dx * (nx - 1).to_double() < 360 else { fail("Duplicate longitude.") }
  }
  let mut interval = 1.0e12
  for i, t in times_s {
    if i > 0 {
      interval = interval.min(t - times_s[i - 1])
    }
    guard t.abs() <= 1.0e12 && (i == 0 || t > times_s[i - 1]) else {
      fail("Invalid times.")
    }
  }
  for cell in cells {
    if cell is Some(v) && !v.valid() {
      fail("Invalid velocity.")
    }
  }
  {
    west,
    south,
    dx,
    dy,
    nx,
    ny,
    periodic,
    interval,
    times: times_s[:].to_owned(),
    cells: cells[:].to_owned(),
  }
}

///|
fn blend(a : Vector, b : Vector, weight : Double) -> Vector {
  {
    east_m_s: a.east_m_s * (1 - weight) + b.east_m_s * weight,
    north_m_s: a.north_m_s * (1 - weight) + b.north_m_s * weight,
  }
}

///|
fn snap(x : Double) -> Double {
  let nearest = (x + 0.5).floor()
  if (x - nearest).abs() < 1.0e-9 {
    nearest
  } else {
    x
  }
}

///|
/// Linear in time, bilinear in longitude/latitude. Never extrapolate or
/// bridge a missing sample with nonzero weight.
pub fn Field::sample(
  self : Field,
  lon : Double,
  lat : Double,
  time_s : Double,
) -> Vector? {
  guard lon >= -180 && lon <= 360 && lat.abs() < 90 && time_s.abs() <= 1.0e12 else {
    return None
  }
  let offset = lon - self.west
  let wrap = offset - 360 * (offset / 360).floor()
  let x = if 360.0 - wrap <= self.dx * 1.0e-9 {
    0.0
  } else {
    snap(wrap / self.dx)
  }
  let y = snap((lat - self.south) / self.dy)
  guard y >= 0 &&
    y <= (self.ny - 1).to_double() &&
    (self.periodic || x <= (self.nx - 1).to_double()) else {
    return None
  }
  let i = x.floor().to_int() % self.nx
  let j = y.floor().to_int()
  let u = x - x.floor()
  let v = y - y.floor()
  fn frame(k : Int32) -> Vector? {
    fn row(r : Int32) -> Vector? {
      let at = (k * self.ny + r) * self.nx
      guard self.cells[at + i] is Some(a) else { return None }
      if u == 0 {
        return Some(a)
      }
      guard self.cells[at + (i + 1) % self.nx] is Some(b) else { return None }
      Some(blend(a, b, u))
    }
    guard row(j) is Some(a) else { return None }
    if v == 0 {
      return Some(a)
    }
    guard row(j + 1) is Some(b) else { return None }
    Some(blend(a, b, v))
  }
  let times = self.times
  if times.length() == 1 {
    return frame(0)
  }
  let mut lo = 0
  let mut hi = times.length() - 1
  guard time_s >= times[lo] && time_s <= times[hi] else { return None }
  while hi - lo > 1 {
    let mid = (lo + hi) / 2
    if time_s >= times[mid] {
      lo = mid
    } else {
      hi = mid
    }
  }
  if time_s == times[lo] {
    return frame(lo)
  }
  if time_s == times[hi] {
    return frame(hi)
  }
  guard frame(lo) is Some(a) && frame(hi) is Some(b) else { return None }
  Some(blend(a, b, (time_s - times[lo]) / (times[hi] - times[lo])))
}

///|
/// A synthetic, steady flow on a cyclic 10-degree grid. No land mask.
pub fn example() -> Field raise {
  let cells = Array::makei(36 * 17, i => {
    let lon = (i % 36 * 10 - 180).to_double() * @math.PI / 180
    let lat = (i / 36 * 10 - 80).to_double() * @math.PI / 180
    Some(Vector::{
      east_m_s: 0.6 * @math.cos(2 * lat),
      north_m_s: 0.15 * @math.sin(lon),
    })
  })
  Field::new(-180, -80, 10, 10, 36, 17, [0], cells, periodic=true)
}
