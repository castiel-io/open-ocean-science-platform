///|
fn bounded(x : Double, limit : Double) -> Json {
  if x.abs() <= limit {
    Json(x)
  } else {
    Json::null()
  }
}

///|
fn summary(p : @reader.Profile) -> Json {
  let counts : Map[String, Int32] = Map([])
  for r in p.rejected {
    counts[r.reason] = counts.get(r.reason).unwrap_or(0) + 1
  }
  {
    "kind": "profile",
    "wmo": Json(p.wmo),
    "cycle": Json(p.cycle),
    "profile": Json(p.index),
    "direction": Json(p.direction),
    "scheme": Json(p.scheme),
    "mode": Json(p.mode),
    "lat": bounded(p.lat, 90),
    "lon": bounded(p.lon, 180),
    "juld": bounded(p.juld, 99999),
    "time_qc": Json(p.time_qc),
    "position_qc": Json(p.position_qc),
    "status": Json(p.status),
    "slots": Json(p.slots),
    "accepted": Json(p.levels.length()),
    "missing": Json(counts.get("missing").unwrap_or(0)),
    "qc": Json(counts.get("qc").unwrap_or(0)),
    "range": Json(counts.get("range").unwrap_or(0)),
    "uncertainty": Json(counts.get("uncertainty").unwrap_or(0)),
  }
}

///|
fn level(p : @reader.Profile, r : @reader.Level) -> Json {
  {
    "kind": "level",
    "wmo": Json(p.wmo),
    "cycle": Json(p.cycle),
    "profile": Json(p.index),
    "direction": Json(p.direction),
    "level": Json(r.index),
    "p_dbar": Json(r.p_dbar),
    "t90_c": Json(r.t90_c),
    "sp": Json(r.sp),
    "p_error": Json(r.p_error),
    "t_error": Json(r.t_error),
    "sp_error": Json(r.sp_error),
  }
}

///|
fn report(p : @reader.Profile, detail : Bool) -> Unit {
  println(summary(p).stringify())
  if detail {
    for r in p.levels {
      println(level(p, r).stringify())
    }
    for r in p.rejected {
      let obj : Json = {
        "kind": "rejected",
        "wmo": Json(p.wmo),
        "cycle": Json(p.cycle),
        "profile": Json(p.index),
        "direction": Json(p.direction),
        "level": Json(r.index),
        "reason": Json(r.reason),
      }
      println(obj.stringify())
    }
  }
}
