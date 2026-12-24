///|
/// Plane clipping preserves the patch's shared edges. A node on the
/// plane is keyed by its own index, a crossing by the unordered edge.
priv struct CutPoint {
  key : String
  vertex : ScalarVertex
}

///|
fn CutPoint::insert(
  self : CutPoint,
  ids : Map[String, Int32],
  points : Array[Json],
) -> Int32 {
  if ids.get(self.key) is Some(i) {
    return i
  }
  let i = points.length()
  let h = intersection(self.vertex.p, 0, None)
  points.push({
    "point_m": h.point_m.array(),
    "lon": Json(h.lon),
    "lat": Json(h.lat),
    "elevation_m": Json(h.elevation_m),
    "value": Json(self.vertex.value),
  })
  ids[self.key] = i
  i
}

///|
/// Process each directed edge once around each face. Only its start
/// may contribute a coincident endpoint, avoiding duplicate points.
fn clip_edge(
  cuts : Array[CutPoint],
  i : Int32,
  j : Int32,
  a : ScalarVertex,
  b : ScalarVertex,
  da : Double,
  db : Double,
) -> Unit {
  if da.abs() <= 1.0e-7 {
    cuts.push({ key: edge_key(i, i), vertex: a, })
  } else if db.abs() > 1.0e-7 && (da < 0) != (db < 0) {
    let t = da / (da - db)
    cuts.push({
      key: edge_key(i, j),
      vertex: {
        p: a.p.offset(b.p.offset(a.p, -1), t),
        value: (1.0 - t) * a.value + t * b.value,
      },
    })
  }
}

///|
fn JoinedPatch::slice(
  self : JoinedPatch,
  unit : Vec,
  offset : Double,
  k : Int32,
  budget : Int32,
) -> (Json, Int32) raise {
  let vertices = self.vertices(k)
  let ids : Map[String, Int32] = Map([])
  let edges : Map[String, Bool] = Map([])
  let points : Array[Json] = []
  let segments : Array[Json] = []
  for (i, j, l) in self.faces {
    guard vertices[i] is Some(a) &&
      vertices[j] is Some(b) &&
      vertices[l] is Some(c) else {
      continue
    }
    let da = unit.dot(a.p) - offset
    let db = unit.dot(b.p) - offset
    let dc = unit.dot(c.p) - offset
    let cuts = []
    clip_edge(cuts, i, j, a, b, da, db)
    clip_edge(cuts, j, l, b, c, db, dc)
    clip_edge(cuts, l, i, c, a, dc, da)
    // Ignore isolated tangencies. Emit every distinct mesh edge when
    // the entire triangle is coplanar, including shared edges once.
    let n = cuts.length()
    if n < 2 {
      continue
    }
    let count = if n == 2 { 1 } else { 3 }
    for m in 0..<count {
      let u = cuts[m].insert(ids, points)
      let v = cuts[(m + 1) % n].insert(ids, points)
      let id = edge_key(u, v)
      if !edges.contains(id) {
        guard segments.length() < budget else { fail("Too many cut segments.") }
        segments.push(Json([u, v]))
        edges[id] = true
      }
    }
  }
  let result : Json = {
    "depth_m": if k == 0 {
      Json::null()
    } else {
      Json(self.depths[k - 1])
    },
    "points": Json::array(points),
    "segments": Json::array(segments),
  }
  (result, budget - segments.length())
}

///|
fn slice_request(f : Map[String, Json]) -> Json raise {
  keys(f, ["n", "grids", "depths_m", "coverage", "normal", "offset_m"])
  guard f.get("normal") is Some(raw) &&
    f.get("offset_m") is Some(Number(d, ..)) &&
    d.abs() <= 7000000 else {
    fail("Expected a plane normal and signed offset.")
  }
  let unit = Ray::new({ x: 0, y: 0, z: 0, }, vector(raw)).unit
  let patch = joined_patch(f)
  let (terrain, remaining) = patch.slice(unit, d, 0, 8192)
  let mut budget = remaining
  let layers : Array[Json] = []
  for k in 0..<patch.depths.length() {
    let (layer, rest) = patch.slice(unit, d, k + 1, budget)
    budget = rest
    layers.push(layer)
  }
  {
    "kind": "slice",
    "normal": unit.array(),
    "offset_m": Json(d),
    "terrain": terrain,
    "layers": Json::array(layers),
    "missing": Json::array(patch.missing),
  }
}
