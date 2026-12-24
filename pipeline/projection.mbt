///|
/// Initial surface bearing, clockwise from local north, in degrees.
pub fn bearing(text : String) -> Double raise {
  let angle = @string.parse_double(text) catch {
    _ => raise Invalid("Expected a numeric bearing in degrees.")
  }
  check_bearing(angle)
  angle
}

///|
fn check_bearing(angle : Double) -> Unit raise {
  guard angle >= 0 && angle <= 360 else {
    raise Invalid("Expected a bearing from 0 to 360 degrees.")
  }
}

///|
fn select_path(path : Settings?, bearing_deg : Double?) -> Settings? raise {
  if bearing_deg is Some(angle) {
    check_bearing(angle)
    if path is None {
      return Some({ top_m: 10, bottom_m: 1000, angle_deg: 2, })
    }
  }
  path
}

///|
/// Retain typed points for preflight. Build JSON for one profile at a time.
priv struct Projection {
  section : @seawater.Section
  levels : Array[@globe.Level]
  track : @globe.Track?
  angle_deg : Double
  bearing_deg : Double
}

///|
fn project_cast(
  c : @changes.Cast,
  result : @analysis.Summary,
  angle_deg : Double,
  bearing_deg : Double,
) -> Projection raise {
  guard @globe.profile(c.lon, c.lat, c.section) is Some(levels) else {
    raise Invalid("Could not project the water column.")
  }
  let track = match result.rays {
    None => None
    Some(pair) => {
      guard @globe.rays(c.lon, c.lat, bearing_deg, pair) is Some(path) else {
        raise Invalid("Could not project the ray branches.")
      }
      Some(path)
    }
  }
  { section: c.section, levels, track, angle_deg, bearing_deg, }
}

///|
fn branch_3d(b : @globe.Branch) -> Json {
  let vertices : Array[Json] = []
  for v in b.vertices {
    let p = v.point
    vertices.push({
      "lon": Json(p.lon),
      "lat": Json(p.lat),
      "depth_m": Json(p.depth_m),
      "x_m": Json(p.x_m),
      "y_m": Json(p.y_m),
      "z_m": Json(p.z_m),
      "range_m": Json(v.range_m),
      "time_s": Json(v.time_s),
    })
  }
  { "stop": Json(stop_name(b.stop)), "vertices": Json::array(vertices) }
}

///|
fn profile_3d(p : @reader.Profile, result : Projection) -> Json {
  let levels : Array[Json] = []
  let rows = result.section.readings().to_array()
  for i, level in result.levels {
    let point = level.point
    let obs = p.levels[i]
    let v = rows[i].values
    levels.push({
      "level": Json(level.level),
      "connected_to_previous": Json(level.connected_to_previous),
      "depth_m": Json(point.depth_m),
      "x_m": Json(point.x_m),
      "y_m": Json(point.y_m),
      "z_m": Json(point.z_m),
      "p_dbar": Json(obs.p_dbar),
      "t90_c": Json(obs.t90_c),
      "sp": Json(obs.sp),
      "sa_g_kg": Json(v.sa_g_kg),
      "ct_c": Json(v.ct_c),
      "rho_kg_m3": Json(v.rho_kg_m3),
      "sigma0_kg_m3": Json(v.sigma0_kg_m3),
      "speed_m_s": Json(v.speed_m_s),
    })
  }
  {
    "kind": "profile3d",
    "wmo": Json(p.wmo),
    "cycle": Json(p.cycle),
    "profile": Json(p.index),
    "direction": Json(p.direction),
    "radius_m": Json(@globe.RADIUS_M),
    "lon": Json(p.lon),
    "lat": Json(p.lat),
    "levels": Json::array(levels),
  }
}

///|
fn ray_3d(
  p : @reader.Profile,
  result : Projection,
  track : @globe.Track,
) -> Json {
  {
    "kind": "ray3d",
    "wmo": Json(p.wmo),
    "cycle": Json(p.cycle),
    "profile": Json(p.index),
    "direction": Json(p.direction),
    "radius_m": Json(@globe.RADIUS_M),
    "angle_deg": Json(result.angle_deg),
    "bearing_deg": Json(result.bearing_deg),
    "source_level": Json(track.source_level),
    "critical_speed_m_s": Json(track.critical_speed_m_s),
    "upper": branch_3d(track.upper),
    "lower": branch_3d(track.lower),
    "ray_cycle": cycle_json(track.cycle),
  }
}

///|
fn emit_projection(
  p : @reader.Profile,
  result : Projection,
  emit : (String) -> Unit,
) -> Unit {
  emit(profile_3d(p, result).stringify())
  if result.track is Some(track) {
    emit(ray_3d(p, result, track).stringify())
  }
}
