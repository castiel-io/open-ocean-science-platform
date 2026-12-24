///|
/// 4 by 2 root tiles. X increases eastward from -180 degrees and
/// Y northward from -90 degrees. Bounds are half-open except at +90.
pub struct Tile {
  level : Int32
  x : Int32
  y : Int32
}

///|
const MAX_LEVEL : Int32 = 16

///|
pub fn Tile::new(level : Int32, x : Int32, y : Int32) -> Tile raise {
  guard level >= 0 &&
    level <= MAX_LEVEL &&
    x >= 0 &&
    x < 4 << level &&
    y >= 0 &&
    y < 2 << level else {
    fail("Invalid tile.")
  }
  { level, x, y, }
}

///|
/// Both signs of 180 degrees own the same seam. At either pole use
/// the canonical longitude of zero, independent of the approach.
pub fn locate(level : Int32, lon : Double, lat : Double) -> Tile raise {
  guard level >= 0 &&
    level <= MAX_LEVEL &&
    @globe.project(lon, lat, 0) is Some(p) else {
    fail("Invalid level or location.")
  }
  let d = 90.0 / (1 << level).to_double()
  // Add the integer origin offset after flooring. Adding 180 degrees
  // first can round a point close to the seam into the next tile.
  let x = ((p.lon / d).floor().to_int() + (2 << level)).clamp(
    min=0,
    max=(4 << level) - 1,
  )
  let y = ((lat / d).floor().to_int() + (1 << level)).clamp(
    min=0,
    max=(2 << level) - 1,
  )
  { level, x, y, }
}

///|
fn Tile::span(self : Tile) -> Double {
  90.0 / (1 << self.level).to_double()
}

///|
pub fn Tile::parent(self : Tile) -> Tile? {
  guard self.level > 0 else { return None }
  Some({ level: self.level - 1, x: self.x / 2, y: self.y / 2, })
}

///|
/// Order is southwest, southeast, northwest, northeast.
pub fn Tile::children(self : Tile) -> Array[Tile] {
  guard self.level < MAX_LEVEL else { return [] }
  Array::makei(4, i => {
    level: self.level + 1,
    x: self.x * 2 + i % 2,
    y: self.y * 2 + i / 2,
  })
}

///|
/// West, east, south, north. Continuing over a pole changes meridian by
/// 180 degrees. This describes travel, not a finite shared polar edge.
pub fn Tile::neighbors(self : Tile) -> Array[Tile] {
  let width = 4 << self.level
  let across : Tile = { ..self, x: (self.x + width / 2) % width, }
  [
    { ..self, x: (self.x + width - 1) % width, },
    { ..self, x: (self.x + 1) % width, },
    if self.y == 0 {
      across
    } else {
      { ..self, y: self.y - 1, }
    },
    if self.y + 1 == width / 2 {
      across
    } else {
      { ..self, y: self.y + 1, }
    },
  ]
}

///|
fn Tile::key(self : Tile) -> Json {
  { "level": Json(self.level), "x": Json(self.x), "y": Json(self.y) }
}

///|
fn Tile::report(self : Tile) -> Json {
  let d = self.span()
  let west = self.x.to_double() * d - 180
  let south = self.y.to_double() * d - 90
  let nearby = self.neighbors()
  {
    "kind": "tile",
    "tile": self.key(),
    "west": Json(west),
    "south": Json(south),
    "east": Json(west + d),
    "north": Json(south + d),
    "parent": match self.parent() {
      None => Json::null()
      Some(p) => p.key()
    },
    "children": Json::array(self.children().map(t => t.key())),
    "neighbors": {
      "west": nearby[0].key(),
      "east": nearby[1].key(),
      "south": nearby[2].key(),
      "north": nearby[3].key(),
    },
  }
}
