///|
pub(all) struct Position {
  lon : Double
  lat : Double
}

///|
pub(all) struct Run {
  dt_s : Double
  steps : Int32
  diffusivity_m2_s : Double
  seed : Int32
}

///|
/// Includes the initial fix and only completely accepted steps.
/// A gap or step limit preserves the last supported fix.
pub struct Track {
  status : String
  points : Array[Position]
  elapsed_s : Double
}

///|
pub fn Run::valid(self : Run) -> Bool {
  self.dt_s >= 0.001 &&
  self.dt_s <= 86400 &&
  self.steps >= 0 &&
  self.steps <= 8192 &&
  self.diffusivity_m2_s >= 0 &&
  self.diffusivity_m2_s <= 10000
}

///|
/// Reproducible streams for experiments. Separate fixed parameter
/// perturbations from the evolving particle noise.
pub fn generator(seed : Int32, stream~ : Int32 = 0) -> @random.Rand {
  let bytes = @buffer.Buffer()
  bytes.write_int_be(seed)
  bytes.write_int_be(stream)
  for _ in 0..<6 {
    bytes.write_int_be(0)
  }
  @random.Rand::chacha8(seed=bytes.to_bytes())
}

///|
/// Two independent standard normal variates via the Box-Muller transform.
pub fn normal_pair(rng : @random.Rand) -> (Double, Double) {
  let radius = (-2.0 * @math.ln(1.0 - rng.double())).sqrt()
  let angle = 2.0 * @math.PI * rng.double()
  (radius * @math.cos(angle), radius * @math.sin(angle))
}

///|
const RAD : Double = @math.PI / 180.0

///|
fn wrap(lon : Double) -> Double {
  if lon >= 180 {
    lon - 360
  } else if lon < -180 {
    lon + 360
  } else {
    lon
  }
}

///|
priv suberror Stop {
  Gap
  Limit
}

///|
/// Integrate angular coordinates. Evaluate the local metric at each stage.
fn Field::rate(
  self : Field,
  p : Position,
  t : Double,
  slip : Vector,
) -> Position raise Stop {
  guard p.lat.abs() <= 89.5 && self.sample(p.lon, p.lat, t) is Some(v) else {
    raise Gap
  }
  let factor = 1.0 / (@globe.RADIUS_M * RAD)
  {
    lon: (v.east_m_s + slip.east_m_s) * factor / @math.cos(p.lat * RAD),
    lat: (v.north_m_s + slip.north_m_s) * factor,
  }
}

///|
fn Field::advance(
  self : Field,
  p : Position,
  t : Double,
  dt : Double,
  slip : Vector,
  sigma : Double,
  rng : @random.Rand,
) -> Position raise Stop {
  guard dt <= self.interval else { raise Limit }
  fn shift(v : Position, scale : Double) -> Position raise Stop {
    let dx = scale * v.lon
    let dy = scale * v.lat
    guard dx.abs() <= self.dx * 0.5 && dy.abs() <= self.dy * 0.5 else {
      raise Limit
    }
    { lon: wrap(p.lon + dx), lat: p.lat + dy, }
  }
  let a = self.rate(p, t, slip)
  let b = self.rate(shift(a, dt / 2), t + dt / 2, slip)
  let c = self.rate(shift(b, dt / 2), t + dt / 2, slip)
  let d = self.rate(shift(c, dt), t + dt, slip)
  let q = shift(
    {
      lon: a.lon + 2 * b.lon + 2 * c.lon + d.lon,
      lat: a.lat + 2 * b.lat + 2 * c.lat + d.lat,
    },
    dt / 6,
  )
  ignore(self.rate(q, t + dt, slip))
  if sigma == 0 {
    return q
  }
  // Isotropic Gaussian displacement on the tangent plane, transported
  // along a great circle from the accepted advective endpoint.
  let (east, north) = normal_pair(rng)
  let distance = @math.hypot(east, north) * sigma
  let factor = RAD * @globe.RADIUS_M
  guard distance <= 0.5 * factor * self.dy.min(self.dx * @math.cos(q.lat * RAD)) else {
    raise Limit
  }
  let angle = @math.atan2(east, north) / RAD
  let bearing = if angle < 0 { angle + 360 } else { angle }
  guard @globe.destination(q.lon, q.lat, bearing, distance) is Some(dest) else {
    raise Gap
  }
  let result : Position = { lon: dest.lon, lat: dest.lat, }
  ignore(self.rate(result, t + dt, slip))
  result
}

///|
/// Forward trajectory. Optional slip is a constant additional local
/// velocity (m/s), e.g. the wind contribution in a hypothetical scenario.
pub fn Field::trace(
  self : Field,
  start : Position,
  time_s : Double,
  run : Run,
  slip~ : Vector = { east_m_s: 0, north_m_s: 0, },
) -> Track raise {
  guard start.lon.abs() <= 180 &&
    start.lat.abs() <= 89.5 &&
    time_s.abs() <= 1.0e12 &&
    run.valid() &&
    slip.valid() else {
    fail("Invalid particle settings.")
  }
  let initial : Position = { lon: wrap(start.lon), lat: start.lat, }
  let points = [initial]
  guard self.sample(initial.lon, initial.lat, time_s) is Some(_) else {
    return { status: "no_data", points, elapsed_s: 0, }
  }
  let rng = generator(run.seed)
  let sigma = (2.0 * run.diffusivity_m2_s * run.dt_s).sqrt()
  let mut status = "complete"
  for i in 0..<run.steps {
    let t = time_s + i.to_double() * run.dt_s
    let next = self.advance(points[i], t, run.dt_s, slip, sigma, rng) catch {
      Gap => {
        status = "no_data"
        break
      }
      Limit => {
        status = "step_limit"
        break
      }
    }
    points.push(next)
  }
  { status, points, elapsed_s: (points.length() - 1).to_double() * run.dt_s, }
}
