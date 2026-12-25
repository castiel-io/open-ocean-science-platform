///|
/// Input is the same regional.json as in the browser. Skip missing levels
/// without renumbering their zero-based position in the pressure grid.
fn main raise {
  let doc = @json.parse(regional, reject_duplicate_keys=true)
  guard doc is { "casts": Array(casts), "pressures": Array(pressures), .. } else {
    abort("Invalid data")
  }
  let output : Array[Json] = []
  for i, cast in casts {
    guard cast is { "lat": Number(lat, ..), "levels": Array(levels), .. } else {
      abort("Invalid cast")
    }
    for j, level in levels {
      if level is Null {
        continue
      }
      guard level
        is {
          "s": Number(sa, ..),
          "t90": Number(t90, ..),
          "p": Number(p, ..),
          ..
        } &&
        pressures[j] == Json::number(p) else {
        abort("Invalid input level")
      }
      let ct = @seawater.conservative_temperature(sa, t90, p).unwrap()
      let water = @seawater.state(sa, ct, p).unwrap()
      let depth = @seawater.depth_m(p, lat).unwrap()
      output.push([
        Json(i),
        Json(j),
        Json(ct),
        Json(water.rho_kg_m3),
        Json(water.speed_m_s),
        Json(water.sigma0_kg_m3),
        Json(depth),
        Json(water.alpha),
        Json(water.beta),
      ])
    }
  }
  println(Json(output).stringify())
}
