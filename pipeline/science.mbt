///|
/// A vertical depth window and an independent grazing angle in degrees.
pub(all) struct Settings {
  top_m : Double
  bottom_m : Double
  angle_deg : Double
}

///|
fn valid(s : Settings) -> Bool {
  s.top_m >= 0 &&
  s.top_m < s.bottom_m &&
  s.bottom_m <= 12000 &&
  s.angle_deg >= 0.1 &&
  s.angle_deg <= 10
}

///|
pub fn settings(text : String) -> Settings raise {
  guard text.split(",").to_array() is [top, bottom, angle] else {
    raise Invalid("Expected top_m,bottom_m,angle_deg.")
  }
  fn parse(v : StringView) -> Double raise {
    @string.parse_double(v) catch {
      _ => raise Invalid("Expected numeric depths and angle.")
    }
  }
  let s : Settings = {
    top_m: parse(top),
    bottom_m: parse(bottom),
    angle_deg: parse(angle),
  }
  guard valid(s) else {
    raise Invalid(
      "Expected 0 <= top < bottom <= 12000 m and angle from 0.1 to 10 degrees.",
    )
  }
  s
}

///|
fn layer(value : @analysis.Layer?) -> Json {
  guard value is Some(x) else { return Json::null() }
  {
    "top_level": Json(x.top_level),
    "bottom_level": Json(x.bottom_level),
    "top_m": Json(x.top_m),
    "bottom_m": Json(x.bottom_m),
    "mid_dbar": Json(x.mid_dbar),
    "ct_c_per_m": Json(x.ct_c_per_m),
    "sa_g_kg_per_m": Json(x.sa_g_kg_per_m),
    "sigma0_kg_m3_per_m": Json(x.sigma0_kg_m3_per_m),
    "n2": Json(x.n2),
    "thermal": Json(x.thermal),
    "haline": Json(x.haline),
    "pressure_overlap": Json(x.pressure_overlap),
  }
}

///|
fn peaks(x : @analysis.Peaks) -> Json {
  {
    "intervals": Json(x.intervals),
    "negative": Json(x.negative),
    "pressure_overlap": Json(x.pressure_overlap),
    "steepest": layer(x.steepest),
    "salinity_gradient": layer(x.salinity_gradient),
    "density_gradient": layer(x.density_gradient),
    "strongest": layer(x.strongest),
  }
}

///|
fn transit(value : @acoustics.Transit?) -> Json {
  guard value is Some(x) else { return Json::null() }
  {
    "one_way_s": Json(x.one_way_s),
    "two_way_s": Json(x.two_way_s),
    "effective_speed_m_s": Json(x.effective_speed_m_s),
    "bias_at_1500_m": Json(x.bias_at_1500_m),
  }
}

///|
fn stop_name(stop : @acoustics.RayStop) -> String {
  match stop {
    Turn => "turn"
    Contact => "contact"
    Edge => "edge"
    Gap => "gap"
  }
}

///|
fn branch(b : @acoustics.RayBranch) -> Json {
  let x = b.endpoint
  {
    "stop": Json(stop_name(b.stop)),
    "vertices": Json(b.vertices.length()),
    "depth_m": Json(x.depth_m),
    "range_m": Json(x.range_m),
    "time_s": Json(x.time_s),
  }
}

///|
fn cycle_json(value : @acoustics.RayCycle?) -> Json {
  match value {
    None => Json::null()
    Some(x) => { "range_m": Json(x.range_m), "time_s": Json(x.time_s) }
  }
}

///|
fn rays(value : @acoustics.RayPair?) -> Json {
  guard value is Some(pair) else { return Json::null() }
  {
    "critical_speed_m_s": Json(pair.critical_speed_m_s),
    "upper": branch(pair.upper),
    "lower": branch(pair.lower),
    "cycle": cycle_json(pair.cycle),
  }
}

///|
priv struct Prepared {
  science : Json
  projection : Projection?
}

///|
fn prepare(
  p : @reader.Profile,
  c : @changes.Cast,
  s : Settings,
  bearing_deg : Double?,
) -> Prepared raise {
  guard @analysis.summarize(p, c, s.top_m, s.bottom_m, s.angle_deg)
    is Some(result) else {
    raise Invalid("Could not match the observed levels to the converted cast.")
  }
  let projection = match bearing_deg {
    None => None
    Some(deg) => Some(project_cast(c, result, s.angle_deg, deg))
  }
  let x = result.minimum
  let science : Json = {
    "kind": "science",
    "wmo": Json(p.wmo),
    "cycle": Json(p.cycle),
    "profile": Json(p.index),
    "direction": Json(p.direction),
    "top_m": Json(s.top_m),
    "bottom_m": Json(s.bottom_m),
    "angle_deg": Json(s.angle_deg),
    "minimum": {
      "level": Json(x.level),
      "depth_m": Json(x.depth_m),
      "speed_m_s": Json(x.speed_m_s),
    },
    "vertical": transit(result.vertical),
    "rays": rays(result.rays),
    "all": peaks(result.all),
    "below_mld": result.below_mld.map(peaks).unwrap_or(Json::null()),
  }
  { science, projection, }
}
