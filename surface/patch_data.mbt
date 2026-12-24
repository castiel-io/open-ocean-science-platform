///|
/// Each field has one scalar per node, southwest first. Field zero is
/// elevation and the other fields are scalar layers in increasing depth.
priv struct GridData {
  tile : Tile
  fields : Array[Array[Double?]]
}

///|
priv struct Target {
  tile : Tile
  grid : GridData
}

///|
fn patch_tile(f : Map[String, Json]) -> Tile raise {
  Tile::new(natural(f, "level"), natural(f, "x"), natural(f, "y"))
}

///|
fn patch_key(doc : Json) -> Tile raise {
  guard doc is Object(f) && f.length() == 3 else {
    fail("Expected level, x and y.")
  }
  patch_tile(f)
}

///|
fn patch_depths(value : Json?) -> Array[Double] raise {
  if value is None {
    return []
  }
  guard value is Some(Array(rows)) && rows.length() <= 16 else {
    fail("Expected up to 16 depth layers.")
  }
  let mut last = -1.0
  let depths = []
  for row in rows {
    guard row is Number(z, ..) && z >= 0 && z <= 12000 && z > last else {
      fail("Expected strictly increasing depths in metres.")
    }
    depths.push(z)
    last = z
  }
  depths
}

///|
fn patch_values(
  value : Json,
  size : Int32,
  heights : Bool,
) -> Array[Double?] raise {
  guard value is Array(rows) && rows.length() == size else {
    fail("Expected one sample per node.")
  }
  let result = []
  for row in rows {
    match row {
      Null => result.push(None)
      Number(x, ..) if (if heights {
          x >= -12000 && x <= 10000
        } else {
          x.abs() <= 1.0e30
        }) => result.push(Some(x))
      _ => fail("Invalid height or scalar.")
    }
  }
  result
}

///|
fn patch_targets(
  f : Map[String, Json],
  n : Int32,
  depths : Array[Double],
) -> (Array[Target], Array[Json]) raise {
  guard f.get("grids") is Some(Array(rows)) &&
    rows.length() <= 1024 &&
    rows.length() * n * n * (depths.length() + 1) <= 32768 else {
    fail("Too many source values.")
  }
  let grids : Map[String, GridData] = Map([])
  let targets : Array[Target] = []
  let missing : Array[Json] = []
  for row in rows {
    guard row is Object(g) && !g.contains("op") && g.get("heights_m") is Some(h) else {
      fail("Expected a grid.")
    }
    keys(g, ["level", "x", "y", "heights_m", "values"])
    let tile = patch_tile(g)
    guard !grids.contains(tile.id()) else { fail("Duplicate grid.") }
    let fields = [patch_values(h, n * n, true)]
    let layers = match g.get("values") {
      None => []
      Some(Array(a)) => a
      _ => fail("Expected one field per depth.")
    }
    guard layers.length() == depths.length() else {
      fail("Layer count mismatch.")
    }
    for k, layer in layers {
      let data = patch_values(layer, n * n, false)
      for i, z in fields[0] {
        if !(z is Some(height) && height < 0 && height + depths[k] <= 0) {
          data[i] = None
        }
      }
      fields.push(data)
    }
    let grid : GridData = { tile, fields, }
    grids[tile.id()] = grid
    if !f.contains("coverage") {
      targets.push({ tile, grid, })
    }
  }
  if f.contains("coverage") {
    guard f.get("coverage") is Some(Array(links)) && links.length() <= 1024 else {
      fail("Expected scheduled coverage.")
    }
    let supplied : Map[String, Bool] = Map([])
    for link in links {
      guard link is Object(row) &&
        !row.contains("op") &&
        row.get("tile") is Some(key) &&
        row.get("source") is Some(source) else {
        fail("Expected tile and source keys.")
      }
      // Topology follows the supplied subset, not the original full view.
      keys(row, ["tile", "source", "stitch"])
      let tile = patch_key(key)
      guard !supplied.contains(tile.id()) else {
        fail("Repeated coverage key.")
      }
      supplied[tile.id()] = true
      if source is Null {
        missing.push(tile.key())
        continue
      }
      let src = patch_key(source)
      let shift = tile.level - src.level
      guard shift >= 0 &&
        tile.x >> shift == src.x &&
        tile.y >> shift == src.y &&
        grids.get(src.id()) is Some(grid) else {
        fail("Expected a loaded ancestor of this target.")
      }
      targets.push({ tile, grid, })
    }
  }
  guard targets.length() * n * n * (depths.length() + 1) <= 32768 else {
    fail("Too many resampled values.")
  }
  (targets, missing)
}

///|
/// Exact dyadic source indices, including the outermost sample. Zero-weight
/// missing nodes have no effect, but never interpolate across a missing value.
fn Target::read(
  self : Target,
  i : Int32,
  j : Int32,
  n : Int32,
) -> Array[Double?] {
  let src = self.grid.tile
  let scale = 1 << (self.tile.level - src.level)
  let x = (self.tile.x - src.x * scale) * (n - 1) + i
  let y = (self.tile.y - src.y * scale) * (n - 1) + j
  let at = y / scale * n + x / scale
  let u = (x % scale).to_double() / scale.to_double()
  let v = (y % scale).to_double() / scale.to_double()
  fn sample(rows : Array[Double?]) -> Double? {
    fn horizontal(k : Int32) -> Double? {
      guard rows[k] is Some(a) else { return None }
      if u == 0 {
        return Some(a)
      }
      guard rows[k + 1] is Some(b) else { return None }
      Some((1 - u) * a + u * b)
    }
    guard horizontal(at) is Some(a) else { return None }
    if v == 0 {
      return Some(a)
    }
    guard horizontal(at + n) is Some(b) else { return None }
    Some((1 - v) * a + v * b)
  }
  self.grid.fields.map(sample)
}
