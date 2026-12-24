///|
/// A physical vertex and its associated scalar. Terrain carries the
/// source elevation, distinct from a point's radial height inside a face.
priv struct ScalarVertex {
  p : Vec
  value : Double
}

///|
fn JoinedPatch::vertices(self : JoinedPatch, k : Int32) -> Array[ScalarVertex?] {
  let z = if k == 0 { 0.0 } else { self.depths[k - 1] }
  self.nodes.map(sample => {
    guard sample.value(k, z) is Some(v) else { return None }
    let r = @globe.RADIUS_M + (if k == 0 { v } else { -z })
    Some({ p: sample.axis.scale(r), value: v, })
  })
}

///|
/// Only the first front-facing intersection on the near hemisphere is
/// visible. Use an inclusive far limit so a layer may meet the seabed.
fn JoinedPatch::probe(
  self : JoinedPatch,
  r : Ray,
  k : Int32,
  limit : Double,
) -> (Json, Double) {
  let vertices = self.vertices(k)
  let mut nearest = limit
  let mut result = Json::null()
  for (i, j, l) in self.faces {
    guard vertices[i] is Some(a) &&
      vertices[j] is Some(b) &&
      vertices[l] is Some(c) &&
      r.triangle(a.p, b.p, c.p) is Some((t, u, v)) &&
      (t < nearest || (t == nearest && result is Null)) else {
      continue
    }
    // Remove small negative roundoff at a shared edge.
    let total = (1.0 - u - v).max(0.0) + u.max(0.0) + v.max(0.0)
    let wa = (1.0 - u - v).max(0.0) / total
    let wb = u.max(0.0) / total
    let wc = v.max(0.0) / total
    nearest = t
    let h = intersection(r.origin.offset(r.unit, t), t, None)
    result = {
      "point_m": h.point_m.array(),
      "distance_m": Json(t),
      "lon": Json(h.lon),
      "lat": Json(h.lat),
      "elevation_m": Json(h.elevation_m),
      "value": Json(a.value * wa + b.value * wb + c.value * wc),
      "indices": Json([i, j, l]),
      "weights": Json([wa, wb, wc]),
    }
  }
  (result, nearest)
}

///|
fn probe_request(f : Map[String, Json]) -> Json raise {
  keys(f, ["n", "grids", "depths_m", "coverage", "origin_m", "direction"])
  let r = ray(f)
  let patch = joined_patch(f)
  let (terrain, stop) = patch.probe(r, 0, 1.0e100)
  let layers : Array[Json] = []
  for k, z in patch.depths {
    let (hit, _) = patch.probe(r, k + 1, stop + 1.0e-7)
    layers.push({ "depth_m": Json(z), "hit": hit })
  }
  {
    "kind": "probe",
    "terrain": terrain,
    "layers": Json::array(layers),
    "missing": Json::array(patch.missing),
  }
}
