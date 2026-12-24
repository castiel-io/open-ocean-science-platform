///|
/// Coordinates are integer sample indices on a common level-16 lattice.
/// They fit in Int32 for side lengths up to 65. Collapse both date-line
/// representations and all longitudes of a pole before looking up a node.
priv struct Lattice {
  n : Int32
  ids : Map[String, Int32]
  nodes : Array[GridNode]
  splits : Map[String, Int32]
}

///|
priv struct GridNode {
  axis : Vec
  level : Int32
  data : Array[Double?]
}

///|
fn Lattice::index(
  self : Lattice,
  target : Target,
  i : Int32,
  j : Int32,
) -> Int32 raise {
  let m = self.n - 1
  let t = target.tile
  let d = m << MAX_LEVEL
  let shift = MAX_LEVEL - t.level
  let y = (t.y * m + j) << shift
  let x = if y == 0 || y == 2 * d {
    2 * d
  } else {
    ((t.x * m + i) << shift) % (4 * d)
  }
  let key = "\{x}/\{y}"
  let level = target.grid.tile.level
  let data = target.read(i, j, self.n)
  if self.ids.get(key) is Some(id) {
    // Higher-resolution sources were inserted first. Equal-resolution
    // sources must describe the same sample, including any missing value.
    let earlier = self.nodes[id]
    guard earlier.level > level || earlier.data == data else {
      fail("Inconsistent shared grid sample.")
    }
    return id
  }
  let lon = (x - 2 * d).to_double() * 90.0 / d.to_double()
  let lat = (y - d).to_double() * 90.0 / d.to_double()
  let axis = node(lon, lat, 0).scale(1.0 / @globe.RADIUS_M)
  let id = self.nodes.length()
  self.ids[key] = id
  self.nodes.push({ axis, level, data, })
  id
}

///|
fn edge_key(a : Int32, b : Int32) -> String {
  if a < b {
    "\{a}/\{b}"
  } else {
    "\{b}/\{a}"
  }
}

///|
/// A fine tile occupies half of its coarse neighbor's edge. Insert each
/// odd fine node into the neighboring coarse triangle as a real vertex.
fn Lattice::boundaries(
  self : Lattice,
  tile : Tile,
  indices : Array[Int32],
  visible : Map[String, Bool],
) -> Unit raise {
  let n = self.n
  let ends = [(0, n), (n - 1, n), (0, 1), ((n - 1) * n, 1)]
  for side, neighbor in tile.neighbors() {
    if (side == 2 && tile.y == 0) ||
      (side == 3 && tile.y + 1 == 2 << tile.level) {
      continue
    }
    let mut other = neighbor
    while other.parent() is Some(p) {
      if visible.contains(p.id()) {
        guard p.level == tile.level - 1 else {
          fail("Unbalanced adjacent tiles.")
        }
        let (start, step) = ends[side]
        for k = 1; k < n - 1; k = k + 2 {
          let at = start + k * step
          self.splits[edge_key(indices[at - step], indices[at + step])] = indices[at]
        }
        break
      }
      other = p
    }
  }
}

///|
/// Splits only lie on original tile boundaries. Cyclic permutations keep
/// outward winding even when two sides of one triangle are subdivided.
fn Lattice::face(
  self : Lattice,
  a : Int32,
  b : Int32,
  c : Int32,
  into : Array[(Int32, Int32, Int32)],
) -> Unit {
  if a == b || b == c || a == c {
    return
  }
  if self.splits.get(edge_key(a, b)) is Some(k) {
    self.face(a, k, c, into)
    self.face(k, b, c, into)
  } else if self.splits.get(edge_key(b, c)) is Some(k) {
    self.face(b, k, a, into)
    self.face(k, c, a, into)
  } else if self.splits.get(edge_key(c, a)) is Some(k) {
    self.face(c, k, b, into)
    self.face(k, a, b, into)
  } else if self.nodes[a].data[0] is Some(_) &&
    self.nodes[b].data[0] is Some(_) &&
    self.nodes[c].data[0] is Some(_) {
    into.push((a, b, c))
  }
}

///|
fn GridNode::value(self : GridNode, k : Int32, z : Double) -> Double? {
  guard self.data[0] is Some(h) else { return None }
  if k > 0 && (h >= 0 || z > -h) {
    return None
  }
  self.data[k]
}

///|
/// Return the camera-relative coordinates in two float32 parts. Compute the
/// displacement before rounding, avoiding cancellation at ocean depths.
fn layer(
  nodes : Array[GridNode],
  triangles : Array[(Int32, Int32, Int32)],
  origin : Vec,
  k : Int32,
  z : Double,
) -> Json {
  let hi : Array[Json] = []
  let lo : Array[Json] = []
  let values : Array[Json] = []
  let faces : Array[Json] = []
  for sample in nodes {
    guard sample.value(k, z) is Some(v) else {
      hi.push(Json::null())
      lo.push(Json::null())
      values.push(Json::null())
      continue
    }
    let radius = @globe.RADIUS_M + (if k == 0 { v } else { -z })
    let p = sample.axis.scale(radius).offset(origin, -1)
    let high : Vec = {
      x: Float::from_double(p.x).to_double(),
      y: Float::from_double(p.y).to_double(),
      z: Float::from_double(p.z).to_double(),
    }
    let low = p.offset(high, -1)
    hi.push(high.array())
    lo.push(
      Json([
        Float::from_double(low.x).to_double(),
        Float::from_double(low.y).to_double(),
        Float::from_double(low.z).to_double(),
      ]),
    )
    values.push(Json(v))
  }
  for (a, b, c) in triangles {
    if !(values[a] is Null || values[b] is Null || values[c] is Null) {
      faces.push(Json([a, b, c]))
    }
  }
  {
    "depth_m": if k == 0 {
      Json::null()
    } else {
      Json(z)
    },
    "values": Json::array(values),
    "high_m": Json::array(hi),
    "low_m": Json::array(lo),
    "triangles": Json::array(faces),
  }
}

///|
priv struct JoinedPatch {
  depths : Array[Double]
  nodes : Array[GridNode]
  faces : Array[(Int32, Int32, Int32)]
  tiles : Array[Json]
  missing : Array[Json]
  splits : Int32
}

///|
/// Projection, probing and clipping all use identical topology and masks.
fn joined_patch(f : Map[String, Json]) -> JoinedPatch raise {
  let n = natural(f, "n")
  guard n >= 3 && n <= 65 && n % 2 == 1 else { fail("Invalid grid size.") }
  let depths = patch_depths(f.get("depths_m"))
  let (targets, missing) = patch_targets(f, n, depths)
  targets.sort_by((a, b) => {
    if a.grid.tile.level != b.grid.tile.level {
      b.grid.tile.level.compare(a.grid.tile.level)
    } else {
      a.tile.id().compare(b.tile.id())
    }
  })
  let visible = Map([])
  for target in targets {
    let id = target.tile.id()
    guard !visible.contains(id) else { fail("Repeated target.") }
    visible[id] = true
  }
  let lattice : Lattice = { n, ids: Map([]), nodes: [], splits: Map([]), }
  let indices : Array[Array[Int32]] = []
  let tiles : Array[Json] = []
  for target in targets {
    let mut t = target.tile
    while t.parent() is Some(p) {
      guard !visible.contains(p.id()) else { fail("Overlapping targets.") }
      t = p
    }
    let ids = []
    for j in 0..<n {
      for i in 0..<n {
        ids.push(lattice.index(target, i, j))
      }
    }
    lattice.boundaries(target.tile, ids, visible)
    indices.push(ids)
    tiles.push({
      "tile": target.tile.key(),
      "source": target.grid.tile.key(),
      "indices": Json(ids),
    })
  }
  let faces = []
  for ids in indices {
    for j in 0..<(n - 1) {
      for i in 0..<(n - 1) {
        let a = j * n + i
        lattice.face(ids[a], ids[a + 1], ids[a + n + 1], faces)
        lattice.face(ids[a], ids[a + n + 1], ids[a + n], faces)
      }
    }
  }
  {
    depths,
    nodes: lattice.nodes,
    faces,
    tiles,
    missing,
    splits: lattice.splits.length(),
  }
}

///|
fn patch_request(f : Map[String, Json]) -> Json raise {
  keys(f, ["origin_m", "n", "depths_m", "grids", "coverage"])
  guard f.get("origin_m") is Some(o) else { fail("Missing local origin.") }
  let origin = vector(o)
  guard origin.x.abs() <= 1.0e9 &&
    origin.y.abs() <= 1.0e9 &&
    origin.z.abs() <= 1.0e9 else {
    fail("Invalid origin.")
  }
  let { depths, nodes, faces, tiles, missing, splits, } = joined_patch(f)
  let fields = []
  for k, z in depths {
    fields.push(layer(nodes, faces, origin, k + 1, z))
  }
  {
    "kind": "patch",
    "origin_m": origin.array(),
    "tiles": Json::array(tiles),
    "missing": Json::array(missing),
    "splits": Json(splits),
    "terrain": layer(nodes, faces, origin, 0, 0),
    "layers": Json::array(fields),
  }
}
