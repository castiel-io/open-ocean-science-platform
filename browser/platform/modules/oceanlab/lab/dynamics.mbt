///|
#export_name("section")
pub fn section(
  distance : Double,
  delta : Double,
  latitude : Double,
  reference : Double,
  pressure : FixedArray[Double],
  salt : FixedArray[Double],
  temp : FixedArray[Double],
) -> FixedArray[FixedArray[Double]] {
  let pressure = Array::from_fixed_array(pressure)
  let salt = Array::from_fixed_array(salt)
  let temp = Array::from_fixed_array(temp)
  write_rows(section_rows(distance, delta, latitude, reference, pressure, salt, temp))
}

///|
fn section_rows(
  distance : Double,
  delta : Double,
  latitude : Double,
  reference : Double,
  pressure : Array[Double],
  salt : Array[Double],
  temp : Array[Double],
) -> Array[Array[Double]] {
  @hydro.lab_section(distance, delta, latitude, reference, pressure, salt, temp)
}

///|
#export_name("mix")
pub fn mix(warm : Double, fresh : Double, temp : Double) -> FixedArray[FixedArray[Double]] {
  write_rows(mix_rows(warm, fresh, temp))
}

///|
fn mix_rows(warm : Double, fresh : Double, temp : Double) -> Array[Array[Double]] {
  try! @hydro.lab_mixing(warm, fresh, temp)
}

///|
#export_name("modeShapes")
pub fn mode_shapes(
  depth : Double, upper : Double, lower : Double, split : Double,
) -> FixedArray[FixedArray[Double]] {
  write_rows(mode_shapes_rows(depth, upper, lower, split))
}

///|
fn mode_shapes_rows(
  depth : Double, upper : Double, lower : Double, split : Double,
) -> Array[Array[Double]] {
  let z = depth * split / 100
  let result = @modes.solve([
    { top_m: 0, bottom_m: z, n2: upper * upper * 1.0e-6 },
    { top_m: z, bottom_m: depth, n2: lower * lower * 1.0e-6 },
  ], 30, 3).unwrap()
  result.modes.map(m => [m.speed_m_s, ..m.displacement])
}

///|
fn path_rows(track : @currents.Track) -> Array[Array[Double]] {
  guard track.status == "complete" else { return [] }
  let scale = 6371.0 * @math.PI / 180
  let origin = track.points[0]
  let dx = scale * @math.cos(origin.lat * @math.PI / 180)
  track.points.map(p => [(p.lon - origin.lon) * dx, (p.lat - origin.lat) * scale])
}

///|
/// A small synthetic, locally rotating flow. Shear sets the velocity
/// increment at one grid spacing in each direction.
fn synthetic_field(east : Double, north : Double, shear : Double) -> @currents.Field raise {
  let cells : Array[@currents.Vector?] = Array::makei(81, i => {
    let x = (i % 9 - 4).to_double()
    let y = (i / 9 - 4).to_double()
    Some({ east_m_s: east - shear * y, north_m_s: north + shear * x })
  })
  @currents.Field::new(-4, 26, 1, 1, 9, 9, [0], cells)
}

///|
/// Currents uses a single deterministic trajectory. Scenarios with a
/// supplied field share the original command's drift reports.
#export_name("paths")
pub fn paths(
  _kind : Int, east : Double, north : Double,
  shear : Double, hours : Double, diffusion : Double,
) -> FixedArray[FixedArray[Double]] {
  write_rows(paths_rows(_kind, east, north, shear, hours, diffusion))
}

///|
fn paths_rows(
  _kind : Int, east : Double, north : Double,
  shear : Double, hours : Double, diffusion : Double,
) -> Array[Array[Double]] {
  let field = try! synthetic_field(east, north, shear)
  let run : @currents.Run = {
    dt_s: hours * 3600 / 96, steps: 96,
    diffusivity_m2_s: diffusion, seed: 5900400,
  }
  let track = try! field.trace({ lon: 0, lat: 30 }, 0, run)
  let rows = path_rows(track)
  for i, row in rows {
    let time = i.to_double() * run.dt_s
    let p = track.points[i]
    let v = field.sample(p.lon, p.lat, time).unwrap()
    row.push(time / 3600)
    row.push(v.east_m_s)
    row.push(v.north_m_s)
  }
  rows
}
