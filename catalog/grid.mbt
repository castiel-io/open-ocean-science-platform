///|
const UNLOCATED : Int32 = 2592

///|
fn cell(lon : Double, lat : Double) -> Int32 {
  let x = ((lon + 180) / 5).to_int() % 72
  let y = ((lat + 90) / 5).to_int().min(35)
  y * 72 + x
}

///|
/// Pack a file ordinal and a length before each validated ASCII record.
/// Bounded pages avoid retaining an object graph per profile or making a
/// second copy of the entire index at finalization.
priv struct Tile {
  pages : Array[Bytes]
  mut current : @buffer.Buffer
  mut count : Int32
}

///|
fn Tile::seal(self : Tile) -> Unit {
  if !self.current.is_empty() {
    self.pages.push(self.current.to_bytes())
    self.current = @buffer.Buffer()
  }
}

///|
fn Tile::append(self : Tile, sequence : Int32, line : BytesView) -> Unit {
  if self.current.length() + 6 + line.length() > 32768 {
    self.seal()
  }
  self.current.write_int_be(sequence)
  self.current.write_byte((line.length() >> 8).to_byte())
  self.current.write_byte((line.length() & 255).to_byte())
  self.current.write_bytes(line)
  self.count += 1
}

///|
fn Tile::scan(self : Tile, scanner : Scanner) -> Unit raise {
  for bytes in self.pages {
    let mut pos = 0
    while pos < bytes.length() {
      let ordinal = (bytes[pos].to_int() << 24) |
        (bytes[pos + 1].to_int() << 16) |
        (bytes[pos + 2].to_int() << 8) |
        bytes[pos + 3].to_int()
      let size = (bytes[pos + 4].to_int() << 8) | bytes[pos + 5].to_int()
      pos += 6
      scanner.row(bytes[pos:pos + size], ordinal~)
      pos += size
    }
  }
}

///|
/// Use for repeated spatial searches. The one-shot Scanner retains less data.
pub struct GridBuilder {
  priv scanner : Scanner
}

///|
pub fn GridBuilder::new() -> GridBuilder raise {
  let scanner = Scanner::new(limit=0)
  scanner.tiles = Some(
    FixedArray::makei(UNLOCATED + 1, _ => {
      pages: [],
      current: @buffer.Buffer(),
      count: 0,
    }),
  )
  { scanner, }
}

///|
pub fn GridBuilder::push(self : GridBuilder, bytes : Bytes) -> Unit raise {
  self.scanner.push(bytes)
}

///|
pub struct Grid {
  priv tiles : FixedArray[Tile]
  total : Int32
  unlocated : Int32
}

///|
pub fn GridBuilder::finish(self : GridBuilder) -> Grid raise {
  let result = self.scanner.finish()
  let tiles = self.scanner.tiles.unwrap()
  for t in tiles {
    t.seal()
  }
  self.scanner.tiles = None
  { tiles, total: result.scanned, unlocated: tiles[UNLOCATED].count, }
}

///|
/// 36 rows south to north, each with 72 columns west to east. Both signs
/// of the antimeridian use column zero. The last row includes +90 degrees.
pub fn Grid::counts(self : Grid) -> Array[Int32] {
  Array::makei(UNLOCATED, i => self.tiles[i].count)
}

///|
fn Scanner::visits(self : Scanner, index : Int32) -> Bool {
  if index == UNLOCATED {
    return self.bounds is None && self.area is None
  }
  let west = (index % 72 * 5 - 180).to_double()
  let south = (index / 72 * 5 - 90).to_double()
  if self.bounds is Some(b) {
    // Cells own their west and south edges. The north pole is the only
    // closed upper edge. Both signs of 180 degrees belong to column zero.
    if b.north < south || (south < 85 && b.south >= south + 5) {
      return false
    }
    let intersects = if b.west <= b.east {
      b.west < west + 5 && b.east >= west
    } else {
      b.west < west + 5 || b.east >= west
    }
    if !intersects && !(west == -180 && b.east == 180) {
      return false
    }
  }
  if self.area is Some(area) {
    // Along a straight path in latitude and longitude, the longitude
    // contribution to length scales by cos(latitude), at most one.
    // Thus even the corner lies within sqrt(2)*2.5 equatorial degrees
    // of the centre, less than 394 km on this sphere.
    let distance = area.distance_km(west + 2.5, south + 2.5).unwrap()
    if distance > area.radius_km + 394 {
      return false
    }
  }
  true
}

///|
/// scanned counts candidate rows. All filters and ordering still use the
/// original record, including ties, wrapped longitudes and missing dates.
pub fn Grid::query(
  self : Grid,
  options : Map[String, String],
) -> ResultSet raise {
  let scanner = from_options(options)
  scanner.has_header = true
  for i, tile in self.tiles {
    if tile.count > 0 && scanner.visits(i) {
      tile.scan(scanner)
    }
  }
  scanner.finish()
}
