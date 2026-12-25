///|
/// A closed circle on a sphere of radius 6,371 km. Coordinates are in degrees.
pub(all) struct Near {
  lon : Double
  lat : Double
  radius_km : Double
}

///|
/// Argo position quality 1 is accepted by default, 8 denotes an estimate.
pub(all) struct Position {
  lon : Double
  lat : Double
  position_qc : Int32
}

///|
/// The index refers to the original array, including any skipped entries.
pub(all) struct Nearby {
  index : Int32
  distance_km : Double
}

///|
const EARTH_KM : Double = 6371.0

///|
const RAD : Double = @math.PI / 180.0

///|
fn Near::valid(self : Near) -> Bool {
  self.lon.abs() <= 180 &&
  self.lat.abs() <= 90 &&
  self.radius_km >= 0 &&
  !self.radius_km.is_inf()
}

///|
/// Parse longitude, latitude, radius in km.
pub fn near(text : String) -> Near raise {
  let fields = text.split(",").to_array()
  guard fields.length() == 3 else {
    fail("expected longitude,latitude,kilometres")
  }
  let area : Near = {
    lon: @string.parse_double(fields[0]),
    lat: @string.parse_double(fields[1]),
    radius_km: @string.parse_double(fields[2]),
  }
  guard area.valid() else { fail("invalid centre or radius") }
  area
}

///|
/// Great-circle distance independent of the radius cutoff. Missing or invalid
/// locations and malformed circles have no defined distance.
pub fn Near::distance_km(self : Near, lon : Double, lat : Double) -> Double? {
  guard self.valid() && lon.abs() <= 180 && lat.abs() <= 90 else { return None }
  if lat.abs() == 90 || self.lat.abs() == 90 {
    return Some(EARTH_KM * ((lat - self.lat).abs() * RAD))
  }
  // Both spellings of the antimeridian must give the same distance and
  // ordering, including when subtracting a small gap from 360 would round.
  let delta = if self.lon.abs() == 180 {
    180.0 - lon.abs()
  } else if lon.abs() == 180 {
    180.0 - self.lon.abs()
  } else {
    (lon - self.lon).abs()
  }
  let d = (if delta > 180 { 360.0 - delta } else { delta }) * RAD
  if d == 0 {
    return Some(EARTH_KM * ((lat - self.lat).abs() * RAD))
  }
  // atan2 of tangential and radial components remains stable near antipodes.
  let p = self.lat * RAD
  let q = lat * RAD
  let h = @math.cos(q) * @math.cos(d)
  let east = @math.cos(q) * @math.sin(d)
  let north = @math.cos(p) * @math.sin(q) - @math.sin(p) * h
  let radial = @math.sin(p) * @math.sin(q) + @math.cos(p) * h
  Some(EARTH_KM * @math.atan2((east * east + north * north).sqrt(), radial))
}

///|
pub fn Near::contains(self : Near, lon : Double, lat : Double) -> Bool {
  self.distance_km(lon, lat) is Some(d) && d <= self.radius_km
}

///|
/// Store valid positions in sparse five-degree cells for repeated searches.
pub struct SpatialIndex {
  priv cells : Map[Int32, Array[(Int32, Position)]]
}

///|
pub fn SpatialIndex::new(points : Array[Position]) -> SpatialIndex {
  let cells : Map[Int32, Array[(Int32, Position)]] = Map([])
  for i, p in points {
    guard p.lon.abs() <= 180 &&
      p.lat.abs() <= 90 &&
      (p.position_qc == 1 || p.position_qc == 8) else {
      continue
    }
    let col = ((p.lon + 180.0) / 5.0).to_int() % 72
    let row = ((p.lat + 90.0) / 5.0).to_int().min(35)
    let cell = row * 72 + col
    match cells.get(cell) {
      None => cells[cell] = [(i, p)]
      Some(bucket) => bucket.push((i, p))
    }
  }
  { cells, }
}

///|
/// Conservative filter for 5° cells numbered west to east, south to north,
/// starting at (-180°, -90°). A hit still needs an exact point test.
pub fn Near::cell_filter(self : Near) -> (Int32) -> Bool {
  guard self.valid() else { return _ => false }
  // Inflate the coarse bounds only, so round-off cannot lose a boundary cell.
  let arc = self.radius_km / EARTH_KM
  let height = arc / RAD + 1.0e-9
  let width = if height + self.lat.abs() >= 90 {
    180.0
  } else {
    // The shortest path cannot reach a latitude beyond this cap.
    // Bound its longitude span using the smallest parallel in the cap.
    height / @math.cos((self.lat.abs() + height) * RAD)
  }
  fn(cell) {
    guard cell >= 0 && cell < 72 * 36 else { return false }
    let y = (cell / 72).to_double() * 5.0 - 87.5
    if (self.lat - y).abs() > height + 2.5 {
      return false
    }
    let x = (cell % 72).to_double() * 5.0 - 177.5
    let delta = (self.lon - x).abs()
    if delta.min(360.0 - delta) > width + 2.5 {
      return false
    }
    // Even the corner is within sqrt(2)*2.5 equatorial degrees (394 km).
    self.distance_km(x, y) is Some(d) && d <= self.radius_km + 394
  }
}

///|
/// Return hits nearest first, breaking ties by original input order.
/// Each candidate is checked against the exact spherical circle.
pub fn SpatialIndex::search(
  self : SpatialIndex,
  area : Near,
  include_estimated~ : Bool = false,
) -> Array[Nearby] {
  let hits : Array[Nearby] = []
  let visits = area.cell_filter()
  for cell, bucket in self.cells {
    if !visits(cell) {
      continue
    }
    for (index, p) in bucket {
      if p.position_qc == 8 && !include_estimated {
        continue
      }
      if area.distance_km(p.lon, p.lat) is Some(d) && d <= area.radius_km {
        hits.push({ index, distance_km: d, })
      }
    }
  }
  hits.sort_by(fn(a, b) {
    let rank = a.distance_km.compare(b.distance_km)
    if rank == 0 {
      a.index.compare(b.index)
    } else {
      rank
    }
  })
  hits
}

///|
/// One-shot radius search. Reuse SpatialIndex for multiple queries.
pub fn Near::search(
  self : Near,
  points : Array[Position],
  include_estimated~ : Bool = false,
) -> Array[Nearby] {
  SpatialIndex::new(points).search(self, include_estimated~)
}
