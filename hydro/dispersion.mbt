///|
fn wavelengths(raw : String) -> Array[Double] raise {
  let km = values(raw, 16)
  let mut prev = 0.0
  for x in km {
    guard x >= 0.01 && x <= 10000 && x > prev else {
      raise @pipeline.Invalid(
        "Expected 1..16 increasing horizontal wavelengths in 0.01..10000 km.",
      )
    }
    prev = x
  }
  km
}

///|
/// Positive-frequency hydrostatic inertia-gravity waves on an f plane.
/// k is the magnitude of the horizontal wavenumber. The group speed is
/// d(omega)/dk, assuming no ambient advection. The 20:1 aspect screen
/// is a conservative modeling choice, not a sharp physical transition.
/// https://staff.cgd.ucar.edu/islas/teaching/4_Shallow_water.pdf
fn dispersion(
  km : Double,
  height : Double,
  c : Double,
  f : Double,
  min_n : Double,
) -> Json {
  let metres = km * 1000
  let k = 2.0 * @math.PI / metres
  let omega = @math.hypot(f, c * k)
  let status = if metres < 20 * height {
    "short_wave"
  } else if omega <= f.abs() || omega >= min_n {
    "outside_band"
  } else {
    "ok"
  }
  let frequency = if status == "ok" { Some(omega) } else { None }
  {
    "wavelength_km": Json(km),
    "k_rad_m": Json(k),
    "status": Json(status),
    "omega_rad_s": number(frequency),
    "period_h": number(frequency.map(v => 2.0 * @math.PI / (3600 * v))),
    "phase_m_s": number(frequency.map(v => v / k)),
    "group_m_s": number(frequency.map(v => c * c * k / v)),
  }
}
