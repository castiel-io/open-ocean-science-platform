///|
pub(all) struct Uncertainty {
  members : Int32
  start_sd_m : Double
  bias_sd_m_s : Double
}

///|
pub struct Member {
  seed : Int32
  start : @currents.Position
  bias : @currents.Vector
  endpoint : @currents.Position
  status : String
  elapsed_s : Double
}

///|
pub struct Spread {
  center : @currents.Position
  r50_m : Double
  r90_m : Double
  rms_m : Double
}

///|
pub struct Cloud {
  members : Array[Member]
  complete : Int32
  no_data : Int32
  step_limit : Int32
  spread : Spread?
}

///|
/// Use a spherical mean and nearest-rank radii. No arbitrary longitude
/// unwrap, no extrapolation of missing members to the final time.
fn distribution(points : Array[@globe.Point]) -> Spread? {
  let n = points.length()
  guard n >= 2 else { return None }
  let mut x = 0.0
  let mut y = 0.0
  let mut z = 0.0
  for p in points {
    x += p.x_m
    y += p.y_m
    z += p.z_m
  }
  let radius = @globe.RADIUS_M
  let length = @math.hypot(@math.hypot(x, y), z)
  guard length > 1.0e-9 * n.to_double() * radius else { return None }
  let scale = radius / length
  guard @globe.inverse(x * scale, y * scale, z * scale) is Some(center) else {
    return None
  }
  let mut squares = 0.0
  let ranges : Array[Double] = []
  for p in points {
    let chord = @math.hypot(
      @math.hypot(p.x_m - center.x_m, p.y_m - center.y_m),
      p.z_m - center.z_m,
    )
    let d = 2.0 * radius * @math.asin((chord / (2 * radius)).min(1.0))
    squares += d * d
    ranges.push(d)
  }
  ranges.sort()
  Some({
    center: { lon: center.lon, lat: center.lat, },
    r50_m: ranges[(n + 1) / 2 - 1],
    r90_m: ranges[(9 * n + 9) / 10 - 1],
    rms_m: (squares / n.to_double()).sqrt(),
  })
}

///|
/// One initial location offset and one persistent velocity perturbation
/// per member, independent of the per-step diffusion stream.
pub fn ensemble(
  field : @currents.Field,
  source : Release,
  config : Uncertainty,
) -> Cloud raise {
  let { members: n, start_sd_m, bias_sd_m_s, } = config
  let { start, time_s, run, } = source
  guard n >= 2 &&
    n <= 4096 &&
    run.valid() &&
    time_s.abs() <= 1.0e12 &&
    run.steps <= 262144 / n &&
    run.seed <= 2147483647 - (n - 1) &&
    start.lon.abs() <= 180 &&
    start.lat.abs() <= 89.5 &&
    start_sd_m >= 0 &&
    start_sd_m <= 100000 &&
    bias_sd_m_s >= 0 &&
    bias_sd_m_s <= 2 else {
    fail("Invalid ensemble settings.")
  }
  let members : Array[Member] = []
  let complete : Array[@globe.Point] = []
  let mut no_data = 0
  let mut step_limit = 0
  for i in 0..<n {
    let seed = run.seed + i
    let rng = @currents.generator(seed, stream=1)
    let (east, north) = @currents.normal_pair(rng)
    let (u, v) = @currents.normal_pair(rng)
    let bias : @currents.Vector = {
      east_m_s: u * bias_sd_m_s,
      north_m_s: v * bias_sd_m_s,
    }
    let angle = @math.atan2(east, north) * 180.0 / @math.PI
    let bearing = if angle < 0 { angle + 360 } else { angle }
    guard @globe.destination(
        start.lon,
        start.lat,
        bearing,
        start_sd_m * @math.hypot(east, north),
      )
      is Some(point) else {
      fail("Invalid release.")
    }
    let origin : @currents.Position = { lon: point.lon, lat: point.lat, }
    // Perturbations outside the integrator's polar limits have no track.
    if origin.lat.abs() > 89.5 {
      no_data += 1
      members.push({
        seed,
        start: origin,
        bias,
        endpoint: origin,
        status: "no_data",
        elapsed_s: 0,
      })
      continue
    }
    let track = field.trace(origin, time_s, { ..run, seed, }, slip=bias)
    let endpoint = track.points[track.points.length() - 1]
    if track.status == "complete" {
      guard @globe.project(endpoint.lon, endpoint.lat, 0) is Some(p) else {
        fail("Invalid endpoint.")
      }
      complete.push(p)
    } else if track.status == "no_data" {
      no_data += 1
    } else {
      step_limit += 1
    }
    members.push({
      seed,
      start: origin,
      bias,
      endpoint,
      status: track.status,
      elapsed_s: track.elapsed_s,
    })
  }
  {
    members,
    complete: complete.length(),
    no_data,
    step_limit,
    spread: distribution(complete),
  }
}
