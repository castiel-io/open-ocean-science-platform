///|
fn big_int(b : Bytes, i : Int32) -> Int32 {
  (b[i].to_int() << 24) |
  (b[i + 1].to_int() << 16) |
  (b[i + 2].to_int() << 8) |
  b[i + 3].to_int()
}

///|
fn little_int(b : Bytes, i : Int32) -> Int32 {
  b[i].to_int() |
  (b[i + 1].to_int() << 8) |
  (b[i + 2].to_int() << 16) |
  (b[i + 3].to_int() << 24)
}

///|
fn little_double(b : Bytes, i : Int32) -> Double {
  let bits = (little_int(b, i + 4).to_int64() << 32) |
    little_int(b, i).reinterpret_as_uint().to_int64()
  bits.reinterpret_as_double()
}

///|
priv struct Bounds {
  x0 : Double
  x1 : Double
  y0 : Double
  y1 : Double
}

///|
fn bounds(data : Bytes, offset : Int32) -> Bounds raise {
  let x0 = little_double(data, offset)
  let y0 = little_double(data, offset + 8)
  let x1 = little_double(data, offset + 16)
  let y1 = little_double(data, offset + 24)
  // Some geographic files overshoot the date line by a fraction of a microdegree.
  guard x0 >= -180.000001 &&
    x1 <= 180.000001 &&
    x0 <= x1 &&
    y0 >= -90 &&
    y1 <= 90 &&
    y0 <= y1 else {
    fail("invalid geographic bounds")
  }
  { x0, x1, y0, y1, }
}

///|
fn Bounds::contains(self : Bounds, x : Double, y : Double) -> Bool {
  x >= self.x0 && x <= self.x1 && y >= self.y0 && y <= self.y1
}

///|
/// Read an uncompressed ESRI Shapefile PolyLine (shape type 3) in geographic
/// degrees. Confirm the source CRS separately. Supports null records, multipart
/// lines, up to 16 MiB of input and at most 500000 vertices.
pub fn shapefile(data : Bytes) -> Coastline raise {
  let size = data.length()
  guard size >= 100 &&
    size <= 16777216 &&
    size % 2 == 0 &&
    big_int(data, 0) == 9994 &&
    big_int(data, 24) == size / 2 &&
    little_int(data, 28) == 1000 &&
    little_int(data, 32) == 3 else {
    fail("expected a two-dimensional PolyLine shapefile")
  }
  let extent = bounds(data, 36)
  let mut cursor = 100
  let mut ordinal = 0
  let mut left = MAX_POINTS
  let arcs = []
  while cursor < size {
    ordinal += 1
    guard size - cursor >= 12 && big_int(data, cursor) == ordinal else {
      fail("invalid record header")
    }
    let words = big_int(data, cursor + 4)
    let base = cursor + 8
    guard words >= 2 && words <= (size - base) / 2 else {
      fail("invalid record length")
    }
    cursor = base + 2 * words
    let kind = little_int(data, base)
    if kind == 0 && words == 2 {
      continue
    }
    guard kind == 3 && words >= 22 else { fail("invalid PolyLine record") }
    let box = bounds(data, base + 4)
    let parts = little_int(data, base + 36)
    let points = little_int(data, base + 40)
    guard points >= 2 &&
      points <= left &&
      parts > 0 &&
      parts <= points / 2 &&
      44 + parts * 4 + points * 16 == words * 2 else {
      fail("invalid part or vertex count")
    }
    left -= points
    let offsets = base + 44
    let vertices = offsets + parts * 4
    guard little_int(data, offsets) == 0 else { fail("invalid first part") }
    let mut first = 0
    for j in 1..<=parts {
      let end = if j == parts {
        points
      } else {
        little_int(data, offsets + j * 4)
      }
      guard end >= first + 2 && end <= points else {
        fail("invalid part boundary")
      }
      let line : Array[Point] = []
      for i in first..<end {
        let x = little_double(data, vertices + i * 16)
        let y = little_double(data, vertices + i * 16 + 8)
        guard box.contains(x, y) && extent.contains(x, y) else {
          fail("vertex outside declared bounds")
        }
        let lon = if x > 180 {
          x - 360.0
        } else if x < -180 {
          x + 360.0
        } else {
          x
        }
        line.push({ lon, lat: y, })
      }
      append_part(arcs, line)
      first = end
    }
  }
  guard !arcs.is_empty() else { fail("no coastline segments") }
  { arcs, }
}
