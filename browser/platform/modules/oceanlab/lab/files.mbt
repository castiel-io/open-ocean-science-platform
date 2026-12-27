///|
#export_name("coastalLine")
pub fn coastal_line(
  data : FixedArray[FixedArray[Double]], setup : Bool, pressure : Double,
  reference : Double, wind : Double, drag : Double,
) -> FixedArray[FixedArray[Double]] {
  let data = read_rows(data)
  write_rows(coastal_line_rows(data, setup, pressure, reference, wind, drag))
}

///|
fn coastal_line_rows(
  data : Array[Array[Double]], setup : Bool, pressure : Double,
  reference : Double, wind : Double, drag : Double,
) -> Array[Array[Double]] {
  let line : Array[@coastal.Station] = data.map(p => {
    { distance_m: p[0], depth_m: p[1] }
  })
  guard @coastal.tsunami_travel(line) is Some(wave) else { return [] }
  let results : Array[Array[Double]] = []
  if !setup {
    for i, sample in wave {
      results.push([line[i].distance_m, sample.elapsed_s, sample.speed_m_s, line[i].depth_m])
    }
    return results
  }
  // Evaluate at most 201 intermediate setups. Each integral still includes
  // every measured water depth, with no decimation of the bathymetry.
  let prefix : Array[@coastal.Station] = [line[0]]
  let stride = (line.length() + 198) / 200
  for i in 1..<line.length() {
    prefix.push(line[i])
    if i % stride != 0 && i + 1 < line.length() { continue }
    guard @coastal.surge_setup(prefix, pressure, reference, wind, drag) is Some(s) else {
      return []
    }
    if results.is_empty() { results.push([0, s.pressure_m, 0, s.pressure_m]) }
    results.push([line[i].distance_m, s.total_m, s.wind_m, s.pressure_m])
  }
  results
}

///|
#export_name("estuaryLine")
pub fn estuary_line(
  data : FixedArray[FixedArray[Double]], river : Double, sea : Double, threshold : Double,
  max_gap : Double, discharge : Double, inflow : Double, outflow : Double,
) -> String {
  let data = read_rows(data)
  let stations : Array[@estuary.Station] = data.map(r => {
    { km: r[0], salinity: if r.length() == 2 { Some(r[1]) } else { None } }
  })
  let rows = @estuary.transect(stations, river, sea, threshold, max_gap, detail=true) catch {
    _ => return "null"
  }
  if discharge > 0 {
    guard @estuary.exchange(discharge, river, inflow, outflow) is Some(flow) else { return "false" }
    rows.push({
      "kind": "exchange", "river_m3_s": Json(discharge),
      "river_salinity": Json(river), "inflow_salinity": Json(inflow),
      "outflow_salinity": Json(outflow), "inflow_m3_s": Json(flow.inflow_m3_s),
      "outflow_m3_s": Json(flow.outflow_m3_s),
      "volume_residual_m3_s": Json(flow.volume_residual_m3_s),
      "salinity_flux_residual_m3_s": Json(flow.salinity_flux_residual_m3_s),
    })
  }
  Json::array(rows).stringify()
}

///|
/// Keep a private immutable field per successful import. Empty means invalid.
#export_name("openDriftGrid")
pub fn open_drift_grid(text : String) -> FixedArray[@currents.Field] {
  let field = @currents.parse_grid(text) catch { _ => return [] }
  [field]
}

///|
fn compute_scenario(
  fields : Array[@currents.Field], kind : String, options : Array[Double],
  params : Array[Double],
) -> Json raise {
  let field = if fields.is_empty() {
    synthetic_field(options[7], options[8], 0.18)
  } else { fields[0] }
  let source : @drift.Release = {
    start: {lon: options[0], lat: options[1]}, time_s: options[2],
    run: {
      dt_s: options[3], steps: options[4].to_int(), diffusivity_m2_s: options[5],
      seed: options[6].to_int(),
    },
  }
  let result = match kind {
    "oil" => report_oil(field, source, params)
    "plastic" => report_plastic(field, source, params)
    _ => report_cloud(field, source, params)
  }
  let trajectory : Array[Json] = []
  if kind == "ensemble" {
    let track = field.trace(source.start, source.time_s, source.run)
    for i, p in track.points {
      trajectory.push({
        "elapsed_s": Json(i.to_double() * source.run.dt_s),
        "lon_lat": pair(p), "status": Json(track.status),
      })
    }
  }
  let report : Json = {
    "kind": Json(kind), "teaching_only": true, "synthetic_grid": Json(fields.is_empty()),
    "start": pair(source.start), "time_s": Json(source.time_s),
    "steps": Json(source.run.steps), "dt_s": Json(source.run.dt_s),
    "diffusivity_m2_s": Json(source.run.diffusivity_m2_s),
    "seed": Json(source.run.seed), "params": Json(params), "result": result,
  }
  Json::array([report, Json::array(trajectory)])
}

///|
#export_name("driftCase")
pub fn drift_case(
  fields : FixedArray[@currents.Field], kind : String, options : FixedArray[Double], params : FixedArray[Double],
) -> String {
  let fields = Array::from_fixed_array(fields)
  let options = Array::from_fixed_array(options)
  let params = Array::from_fixed_array(params)
  let output = compute_scenario(fields, kind, options, params) catch { _ => return "null" }
  output.stringify()
}
