///|
/// Emit a scalar or JSON null, including for measurements with value zero.
fn number(value : Double?) -> Json {
  match value {
    Some(x) => Json(x)
    None => Json::null()
  }
}

///|
fn bounded(x : Double, limit : Double) -> Json {
  if x.abs() <= limit {
    Json(x)
  } else {
    Json::null()
  }
}

///|
fn summary(p : @reader.Profile, cast : @changes.Cast?) -> Json {
  let (mld, heat) = match cast {
    None => (None, None)
    Some(c) => c.diagnostics()
  }
  let counts : Map[String, Int32] = Map([])
  for r in p.rejected {
    counts[r.reason] = counts.get(r.reason).unwrap_or(0) + 1
  }
  {
    "kind": "profile",
    "mld_m": number(mld),
    "heat_j_m2": number(heat),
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
fn level(
  p : @reader.Profile,
  r : @reader.Level,
  row : @seawater.Reading?,
) -> Json {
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
    "depth_m": number(row.map(x => x.depth_m)),
    "sa_g_kg": number(row.map(x => x.values.sa_g_kg)),
    "ct_c": number(row.map(x => x.values.ct_c)),
    "rho_kg_m3": number(row.map(x => x.values.rho_kg_m3)),
    "speed_m_s": number(row.map(x => x.values.speed_m_s)),
    "sigma0_kg_m3": number(row.map(x => x.values.sigma0_kg_m3)),
  }
}

///|
fn report(
  p : @reader.Profile,
  detail : Bool,
  cast : @changes.Cast?,
  emit : (String) -> Unit,
) -> Unit {
  emit(summary(p, cast).stringify())
  if detail {
    let readings = cast.map(c => c.section.readings())
    for r in p.levels {
      let row = match readings {
        None => None
        Some(it) => it.next()
      }
      emit(level(p, r, row).stringify())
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
      emit(obj.stringify())
    }
  }
}
