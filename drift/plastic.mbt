///|
/// Fixed-density sphere in a depth-uniform fluid. Dynamic viscosity is
/// measured in Pa s. Both densities are in kg/m³.
pub(all) struct Sphere {
  diameter_um : Double
  density : Double
  water_density : Double
  viscosity_pa_s : Double
}

///|
pub struct Settling {
  down_m_s : Double
  reynolds : Double
}

///|
/// Signed Stokes terminal speed with a conservative creeping-flow cutoff.
/// https://www.ldeo.columbia.edu/~martins/eda/sed_trans.html
pub fn settling(s : Sphere) -> Settling raise {
  guard s.diameter_um >= 1 &&
    s.diameter_um <= 5000 &&
    s.density >= 1 &&
    s.density <= 5000 &&
    s.water_density >= 950 &&
    s.water_density <= 1100 &&
    s.viscosity_pa_s >= 0.0001 &&
    s.viscosity_pa_s <= 0.01 else {
    fail("Invalid sphere or fluid.")
  }
  let diameter = s.diameter_um * 1.0e-6
  let down_m_s = 9.80665 *
    (s.density - s.water_density) *
    diameter *
    diameter /
    (18 * s.viscosity_pa_s)
  let reynolds = s.water_density * down_m_s.abs() * diameter / s.viscosity_pa_s
  guard reynolds <= 0.1 else { fail("Beyond Stokes regime.") }
  { down_m_s, reynolds, }
}

///|
pub struct Transport {
  settling : Settling
  track : @currents.Track
  dt_s : Double
  depths_m : Array[Double]
  deposited : Bool
}

///|
/// Integrate horizontal transport only to the first bottom contact.
/// If that time falls inside a step, use equal shortened steps ending
/// at contact. Buoyant particles stay mobile at the surface.
pub fn plastic(
  field : @currents.Field,
  source : Release,
  s : Sphere,
  initial_m : Double,
  bottom_m : Double,
) -> Transport raise {
  let run = source.run
  guard run.valid() &&
    bottom_m > 0 &&
    bottom_m <= 12000 &&
    initial_m >= 0 &&
    initial_m <= bottom_m else {
    fail("Invalid water column or integration.")
  }
  let w = settling(s)
  let horizon = run.dt_s * run.steps.to_double()
  let contact = w.down_m_s > 0 && bottom_m - initial_m <= w.down_m_s * horizon
  let shorter = if contact {
    let t = ((bottom_m - initial_m) / w.down_m_s).min(horizon)
    if t == 0 {
      { ..run, steps: 0, }
    } else {
      let count = (t / run.dt_s).ceil().to_int().min(run.steps)
      guard count >= 1 && t / count.to_double() >= 0.001 else {
        fail("Unresolved bottom contact.")
      }
      { ..run, steps: count, dt_s: t / count.to_double(), }
    }
  } else {
    run
  }
  let track = field.trace(source.start, source.time_s, shorter)
  let deposited = contact && track.status == "complete"
  let dt_s = shorter.dt_s
  let depths_m = Array::makei(track.points.length(), i => {
    if deposited && i == track.points.length() - 1 {
      bottom_m
    } else {
      (initial_m + w.down_m_s * i.to_double() * dt_s).max(0.0).min(bottom_m)
    }
  })
  { settling: w, track, dt_s, depths_m, deposited, }
}
