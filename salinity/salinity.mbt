///|
/// McDougall et al. (2012), sections 5–7. SA in g/kg, SP dimensionless.
/// https://os.copernicus.org/articles/8/1123/2012/
/// Non-Baltic water requires an explicit Absolute Salinity Anomaly Ratio.
pub fn absolute(sp : Double, saar : Double) -> Double? {
  guard sp >= 0 && sp <= 42 && saar.abs() < 1 else { return None }
  Some(sp * (35.16504 / 35.0) * (1.0 + saar))
}

///|
fn Line::at(self : Line, x : Double) -> Double {
  let mut i = 1
  while i + 1 < self.axis.length() && self.axis[i] < x {
    i += 1
  }
  let a = self.axis[i - 1]
  let t = (x - a) / (self.axis[i] - a)
  self.values[i - 1] + t * (self.values[i] - self.values[i - 1])
}

///|
priv struct Corner {
  offset : Int32
  weight : Double
}

///|
/// Missing or opposite-basin corners receive the mean of supported corners
/// on the same pressure surface. A dry cell never defaults to zero anomaly.
fn Atlas::plane(self : Atlas, corners : Array[Corner], k : Int32) -> Double? {
  let mut n = 0
  let mut sum = 0.0
  let mut value = 0.0
  let mut missing = 0.0
  for c in corners {
    if c.offset >= 0 && self.ratios[c.offset + k].abs() < 1 {
      let ratio = self.ratios[c.offset + k]
      sum += ratio
      value += c.weight * ratio
      n += 1
    } else {
      missing += c.weight
    }
  }
  guard n > 0 else { return None }
  Some(value + missing * (sum / n.to_double()))
}

///|
/// Longitude wraps in degrees east. Pressure is sea pressure in dbar.
/// Use a separate Baltic relation and keep the two sides of the Isthmus
/// of Panama apart. A successful interpolation is not a land/sea test.
pub fn Atlas::salinity(
  self : Atlas,
  sp : Double,
  p_dbar : Double,
  lon : Double,
  lat : Double,
) -> Double? {
  guard sp >= 0 &&
    sp <= 42 &&
    p_dbar >= 0 &&
    p_dbar <= 12000 &&
    lon.abs() <= 1080 &&
    lat >= -86 &&
    lat <= 90 else {
    return None
  }
  let x = lon - 360.0 * (lon / 360.0).floor()
  if lat > self.west.axis[0] &&
    lat < self.west.axis[2] &&
    x > self.west.values[1] &&
    x < self.east.values[0] &&
    x >= self.west.at(lat) &&
    x <= self.east.at(lat) {
    return Some(0.087 + sp * ((35.16504 - 0.087) / 35.0))
  }
  let gx = x / 4.0
  let gy = (lat + 86.0) / 4.0
  let ix = gx.to_int().min(89)
  let iy = gy.to_int().min(43)
  let u = gx - ix.to_double()
  let v = gy - iy.to_double()
  let line = self.divide
  let cut = x >= line.axis[0] &&
    x <= line.axis[5] - 0.001 &&
    lat >= line.values[5] &&
    lat <= line.values[0]
  let above = lat >= line.at(x)
  let corners : Array[Corner] = []
  let mut count = 0
  for dx in 0..<2 {
    for dy in 0..<2 {
      let i = ix + dx
      let j = iy + dy
      let c = i * 45 + j
      count = count.max(self.levels[c])
      let other = cut &&
        ((4 * j - 86).to_double() >= line.at((4 * i).to_double())) != above
      let w = if dx == 0 { 1.0 - u } else { u }
      let h = if dy == 0 { 1.0 - v } else { v }
      corners.push({ offset: if other { -1 } else { c * 45 }, weight: w * h, })
    }
  }
  guard count > 0 else { return None }
  let mut k = 0
  while k + 1 < count && self.pressure[k + 1] <= p_dbar {
    k += 1
  }
  guard self.plane(corners, k) is Some(lower) else { return None }
  // Below the deepest wet level use that level's value.
  if k + 1 == count || self.pressure[k] == p_dbar {
    return absolute(sp, lower)
  }
  guard self.plane(corners, k + 1) is Some(upper) else { return None }
  let t = (p_dbar - self.pressure[k]) /
    (self.pressure[k + 1] - self.pressure[k])
  absolute(sp, lower + t * (upper - lower))
}
