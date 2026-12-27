///|
fn hit_json(hit : Hit?) -> Json {
  guard hit is Some(h) else { return Json::null() }
  {
    "point_m": h.point_m.array(),
    "lon": Json(h.lon),
    "lat": Json(h.lat),
    "distance_m": Json(h.distance_m),
    "elevation_m": Json(h.elevation_m),
    "face": match h.face {
      Some(i) => Json(i)
      None => Json::null()
    },
  }
}

///|
fn vector(input : Json) -> Vec raise {
  guard input is Array([Number(x, ..), Number(y, ..), Number(z, ..)]) else {
    fail("Expected a Cartesian triple.")
  }
  { x, y, z, }
}

///|
fn ray(fields : Map[String, Json]) -> Ray raise {
  guard fields.get("origin_m") is Some(origin) &&
    fields.get("direction") is Some(direction) else {
    fail("Expected both ray origin and direction.")
  }
  Ray::new(vector(origin), vector(direction))
}

///|
fn natural(fields : Map[String, Json], key : String) -> Int32 raise {
  guard fields.get(key) is Some(Number(n, ..)) &&
    n >= 0 &&
    n <= 262144 &&
    n == n.floor() else {
    fail("Expected a tile index or sample count.")
  }
  n.to_int()
}

///|
fn keys(fields : Map[String, Json], allowed : Array[String]) -> Unit raise {
  for key, _ in fields {
    guard key == "op" || allowed.contains(key) else {
      fail("Unexpected surface field.")
    }
  }
}

///|
fn mesh_request(fields : Map[String, Json]) -> Mesh raise {
  keys(fields, [
    "level", "x", "y", "n", "heights_m", "stitch", "origin_m", "direction",
  ])
  let tile = Tile::new(
    natural(fields, "level"),
    natural(fields, "x"),
    natural(fields, "y"),
  )
  let n = natural(fields, "n")
  guard n >= 2 &&
    n <= 65 &&
    fields.get("heights_m") is Some(Array(heights)) &&
    heights.length() == n * n else {
    fail("Expected a square of terrain samples.")
  }
  let values = []
  for z in heights {
    match z {
      Null => values.push(None)
      Number(v, ..) => values.push(Some(v))
      _ => fail("Expected metres or null.")
    }
  }
  let stitch = []
  match fields.get("stitch") {
    None => ()
    Some(Array(sides)) =>
      for side in sides {
        guard side is String(s) else { fail("Expected a seam name.") }
        stitch.push(s)
      }
    _ => fail("Expected an edge list.")
  }
  tile.mesh(n, values, stitch~)
}

///|
/// op=probe picks terrain and scalar layers. op=slice clips the same
/// joined surface with an arbitrary Cartesian plane.
/// op=patch joins adjacent grids and projects optional scalar depth layers.
/// op=view selects tiles from a perspective camera under explicit limits.
/// op=schedule takes a view, resident (MRU first) and pending tile keys,
/// capacity, max_loads and max_pending. Apply cancellations and evictions
/// before loading. Only confirmed resident entries can supply coverage.
/// Parse a bounded request. op=tile takes level and lon/lat. op=mesh takes
/// level, x, y, n and heights_m. op=etopo takes lon, lat and response.
/// op=sphere takes origin_m and direction, also optional as a pair for meshes.
pub fn execute(request : String) -> Json raise {
  guard request.length() <= 262144 else { fail("Surface request too large.") }
  let doc = parse_bounded(request)
  guard doc is Object(fields) && fields.get("op") is Some(String(op)) else {
    fail("Expected a surface operation.")
  }
  let mesh = match op {
    "view" => return view_request(fields).report()
    "schedule" => return schedule_request(fields)
    "patch" => return patch_request(fields)
    "probe" => return probe_request(fields)
    "slice" => return slice_request(fields)
    "tile" => {
      keys(fields, ["level", "lon", "lat"])
      guard doc is { "lon": Number(lon, ..), "lat": Number(lat, ..), .. } else {
        fail("Expected a geographic position.")
      }
      return locate(natural(fields, "level"), lon, lat).report()
    }
    "sphere" => {
      keys(fields, ["origin_m", "direction"])
      return { "kind": "sphere", "hit": hit_json(ray(fields).sphere()) }
    }
    "mesh" => mesh_request(fields)
    "etopo" => {
      keys(fields, ["lon", "lat", "response", "origin_m", "direction"])
      guard doc
        is {
          "lon": Number(lon, ..),
          "lat": Number(lat, ..),
          "response": Object(samples),
          ..
        } else {
        fail("Expected a position and a sample response.")
      }
      etopo(Json::object(samples).stringify(), lon, lat)
    }
    _ => fail("Unknown surface operation.")
  }
  let hit = if fields.contains("origin_m") || fields.contains("direction") {
    ray(fields).terrain(mesh)
  } else {
    None
  }
  let triangles = mesh.triangles.map(face => {
    let (a, b, c) = face
    Json([a, b, c])
  })
  {
    "kind": Json(op),
    "vertices_m": Json::array(mesh.vertices_m.map(v => v.array())),
    "sample_indices": Json(mesh.sample_indices),
    "triangles": Json::array(triangles),
    "hit": hit_json(hit),
  }
}

///|
/// RC3 deprecates the depth label without a replacement. Keep the tighter
/// input limit here instead of accepting the parser default of 128.
#warnings("-deprecated")
fn parse_bounded(text : String) -> Json raise {
  @json.parse(text, reject_duplicate_keys=true, max_nesting_depth=16)
}
