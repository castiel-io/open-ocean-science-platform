///|
/// Stitch edges face selected neighbors exactly one level coarser.
pub struct VisibleTile {
  tile : Tile
  span_px : Double
  stitch : Array[String]
}

///|
pub struct Selection {
  tiles : Array[VisibleTile]
  checks : Int32
  horizon_culled : Int32
  frustum_culled : Int32
  level_limited : Int32
  tile_limited : Int32
  work_limited : Int32
  balance_limited : Int32
}

///|
fn Tile::id(self : Tile) -> String {
  "\{self.level}/\{self.x}/\{self.y}"
}

///|
/// A pole is a single shared vertex, not an edge to stitch.
fn Tile::seams(self : Tile, previous : Map[String, Bool]) -> Array[String] {
  let out = []
  let names = ["west", "east", "south", "north"]
  if self.level > 0 {
    for i, n in self.neighbors() {
      if (i == 2 && self.y == 0) || (i == 3 && self.y + 1 == 2 << self.level) {
        continue
      }
      if previous.contains(n.parent().unwrap().id()) {
        out.push(names[i])
      }
    }
  }
  out
}

///|
fn priority(a : (Tile, Double), b : (Tile, Double)) -> Int32 {
  let (t, x) = a
  let (u, y) = b
  if x != y {
    y.compare(x)
  } else if t.y != u.y {
    t.y.compare(u.y)
  } else {
    t.x.compare(u.x)
  }
}

///|
/// Refine breadth first, then by estimated angular footprint within
/// each level. Charge all four tests before replacing a parent. If the
/// children cannot fit or refinement would violate 2:1 edge balance,
/// keep the parent so that limits only reduce detail, never coverage.
pub fn Camera::select(
  self : Camera,
  tile_px~ : Double = 256.0,
  max_level~ : Int32 = 16,
  max_tiles~ : Int32 = 256,
  max_checks~ : Int32 = 8192,
) -> Selection raise {
  guard tile_px >= 1 &&
    tile_px <= 65536 &&
    max_level >= 0 &&
    max_level <= MAX_LEVEL &&
    max_tiles >= 8 &&
    max_tiles <= 1024 &&
    max_checks >= 8 &&
    max_checks <= 32768 else {
    fail("Invalid tile selection limits.")
  }
  let volume = self.volume()
  let mut checks = 0
  let mut horizon = 0
  let mut frustum = 0
  let mut by_level = 0
  let mut by_tiles = 0
  let mut by_work = 0
  let mut by_balance = 0
  fn screen(tile : Tile, into : Array[(Tile, Double)]) -> Unit {
    checks += 1
    match volume.classify(tile) {
      BehindHorizon => horizon += 1
      OutsideFrustum => frustum += 1
      Candidate(size) => into.push((tile, size))
    }
  }
  let mut active = []
  for i in 0..<8 {
    screen({ level: 0, x: i % 4, y: i / 4, }, active)
  }
  let selected : Array[VisibleTile] = []
  let mut previous : Map[String, Bool] = Map([])
  while !active.is_empty() {
    active.sort_by(priority)
    let retained : Map[String, Bool] = Map([])
    let next = []
    for i, (tile, span_px) in active {
      let stitch = tile.seams(previous)
      if span_px > tile_px {
        if tile.level >= max_level {
          by_level += 1
        } else if !stitch.is_empty() {
          by_balance += 1
        } else if checks + 4 > max_checks {
          by_work += 1
        } else {
          let children = []
          for t in tile.children() {
            screen(t, children)
          }
          let remaining = active.length() - i - 1
          if selected.length() + remaining + next.length() + children.length() <=
            max_tiles {
            next.append(children)
            continue
          }
          by_tiles += 1
        }
      }
      selected.push({ tile, span_px, stitch, })
      retained[tile.id()] = true
    }
    previous = retained
    active = next
  }
  {
    tiles: selected,
    checks,
    horizon_culled: horizon,
    frustum_culled: frustum,
    level_limited: by_level,
    tile_limited: by_tiles,
    work_limited: by_work,
    balance_limited: by_balance,
  }
}

///|
fn Selection::report(self : Selection) -> Json {
  let rows : Array[Json] = []
  for item in self.tiles {
    let t = item.tile
    rows.push({
      "level": Json(t.level),
      "x": Json(t.x),
      "y": Json(t.y),
      "stitch": Json(item.stitch),
      "span_px": Json(item.span_px),
    })
  }
  {
    "kind": "view",
    "tiles": Json::array(rows),
    "checks": Json(self.checks),
    "horizon_culled": Json(self.horizon_culled),
    "frustum_culled": Json(self.frustum_culled),
    "limited": {
      "level": Json(self.level_limited),
      "tiles": Json(self.tile_limited),
      "work": Json(self.work_limited),
      "balance": Json(self.balance_limited),
    },
  }
}

///|
fn view_request(fields : Map[String, Json]) -> Selection raise {
  keys(fields, [
    "origin_m", "direction", "up", "fov_y_deg", "width", "height", "near_m", "far_m",
    "tile_px", "max_level", "max_tiles", "max_checks", "elevations_m",
  ])
  fn num(name : String, fallback : Double) -> Double raise {
    match fields.get(name) {
      None => fallback
      Some(Number(v, ..)) => v
      _ => fail("Expected a camera parameter.")
    }
  }
  fn int_value(name : String, fallback : Int32) -> Int32 raise {
    if fields.contains(name) {
      natural(fields, name)
    } else {
      fallback
    }
  }
  let (min_m, max_m) = match fields.get("elevations_m") {
    None => (-12000.0, 10000.0)
    Some(Array([Number(a, ..), Number(b, ..)])) => (a, b)
    _ => fail("Expected minimum and maximum elevation.")
  }
  guard fields.get("origin_m") is Some(origin) &&
    fields.get("direction") is Some(direction) &&
    fields.get("up") is Some(up) else {
    fail("Expected a camera frame.")
  }
  let camera : Camera = {
    origin_m: vector(origin),
    direction: vector(direction),
    up: vector(up),
    fov_y_deg: num("fov_y_deg", 0),
    width: natural(fields, "width"),
    height: natural(fields, "height"),
    near_m: num("near_m", 1),
    far_m: num("far_m", 2.0e9),
    min_m,
    max_m,
  }
  camera.select(
    tile_px=num("tile_px", 256),
    max_level=int_value("max_level", 16),
    max_tiles=int_value("max_tiles", 256),
    max_checks=int_value("max_checks", 8192),
  )
}
