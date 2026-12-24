///|
/// Longitude and latitude in degrees, east and north positive.
pub(all) struct Box {
  west : Double
  south : Double
  east : Double
  north : Double
}

///|
pub fn box(text : String) -> Box raise {
  let parts = text.split(",").to_array()
  guard parts.length() == 4 else { fail("expected west,south,east,north") }
  let w = @string.parse_double(parts[0])
  let s = @string.parse_double(parts[1])
  let e = @string.parse_double(parts[2])
  let n = @string.parse_double(parts[3])
  guard w.abs() <= 180 && e.abs() <= 180 && s >= -90 && n <= 90 && s <= n else {
    fail("invalid extent")
  }
  { west: w, south: s, east: e, north: n, }
}

///|
/// An interval running eastward from west to east, with both boundaries included.
pub fn Box::contains(self : Box, lon : Double, lat : Double) -> Bool {
  guard lon.abs() <= 180 &&
    lat.abs() <= 90 &&
    self.west.abs() <= 180 &&
    self.east.abs() <= 180 &&
    self.south >= -90 &&
    self.north <= 90 &&
    lat >= self.south &&
    lat <= self.north else {
    return false
  }
  if lon.abs() == 180 && (self.west.abs() == 180 || self.east.abs() == 180) {
    return true
  }
  if self.west > self.east {
    lon >= self.west || lon <= self.east
  } else {
    lon >= self.west && lon <= self.east
  }
}

///|
pub(all) struct Level {
  index : Int32
  depth_m : Double
  value : Double
}

///|
pub(all) struct Gradient {
  from_m : Double
  to_m : Double
  per_m : Double
}

///|
/// Largest absolute slope, keeping its sign. A missing level or a gap wider
/// than 100 m splits the profile. Ties go to the shallower interval.
pub fn steepest(levels : Array[Level]) -> Gradient? {
  let mut result : Gradient? = None
  let mut best = 0.0
  for i, b in levels {
    guard b.depth_m >= 0 &&
      b.depth_m <= 12000 &&
      b.index >= 0 &&
      b.value.abs() < 99999 else {
      return None
    }
    if i == 0 {
      continue
    }
    let a = levels[i - 1]
    let dz = b.depth_m - a.depth_m
    guard b.index > a.index && dz > 0 else { return None }
    if b.index - a.index > 1 || dz > 100 {
      continue
    }
    let slope = (b.value - a.value) / dz
    if slope.is_inf() {
      return None
    }
    if slope.abs() > best {
      best = slope.abs()
      result = Some({ from_m: a.depth_m, to_m: b.depth_m, per_m: slope, })
    }
  }
  result
}
