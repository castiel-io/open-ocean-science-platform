///|
#export_name("tsunami")
pub fn tsunami(distance : Double, deep : Double, coast : Double) -> FixedArray[FixedArray[Double]] {
  write_rows(tsunami_rows(distance, deep, coast))
}

///|
fn tsunami_rows(distance : Double, deep : Double, coast : Double) -> Array[Array[Double]] {
  // Smooth idealised shelf break over the last 40% of the path.
  let line : Array[@coastal.Station] = Array::makei(101, i => {
    let x = i.to_double() / 100
    let f = ((x - 0.6) / 0.4).max(0.0)
    { distance_m: distance * x * 1000, depth_m: deep - (deep - coast) * f * f * (3 - 2 * f) }
  })
  let arrivals = @coastal.tsunami_travel(line).unwrap()
  Array::makei(line.length(), i => {
    let a = arrivals[i]
    [line[i].distance_m / 1000, a.elapsed_s / 60, a.speed_m_s, line[i].depth_m]
  })
}

///|
#export_name("surge")
pub fn surge(
  wind : Double, pressure : Double, depth : Double, distance : Double,
) -> FixedArray[FixedArray[Double]] {
  write_rows(surge_rows(wind, pressure, depth, distance))
}

///|
fn surge_rows(
  wind : Double, pressure : Double, depth : Double, distance : Double,
) -> Array[Array[Double]] {
  let line : Array[@coastal.Station] = [{ distance_m: 0, depth_m: 2 * depth }]
  let rows : Array[Array[Double]] = []
  for i in 1..<61 {
    let f = i.to_double() / 60
    let km = distance * f
    line.push({ distance_m: km * 1000, depth_m: depth * (2 - f) })
    let a = @coastal.surge_setup(line, pressure, 1013.25, wind, 0.0014).unwrap()
    if i == 1 {
      rows.push([0, a.pressure_m, 0, a.pressure_m])
    }
    rows.push([km, a.total_m, a.wind_m, a.pressure_m])
  }
  rows
}

///|
#export_name("plume")
pub fn plume(
  river : Double, sea : Double, out : Double, threshold : Double,
) -> String {
  let flow = @estuary.exchange(river, 0, sea, out).unwrap()
  let scale = 5.0 + 18 * (river / 5000).sqrt()
  let points : Array[@estuary.Station] = Array::makei(81, i => {
    let km = i.to_double() * 1.5
    let s = sea - (sea - out) * @math.exp(-km / scale)
    { km, salinity: Some(s) }
  })
  let rows = try! @estuary.transect(points, 0, sea, threshold / 100, 2, detail=true)
  Json::array([Json(flow.inflow_m3_s), Json(flow.outflow_m3_s), ..rows]).stringify()
}
