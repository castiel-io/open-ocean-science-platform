///|
fn setup(steps : Int32) -> Run {
  { dt_s: 600, steps, diffusivity_m2_s: 0, seed: 13, }
}

///|
test "angular advection uses the local radius and wraps longitude" {
  let g = Field::new(
    0,
    50,
    90,
    20,
    4,
    2,
    [0],
    Array::make(8, Some({ east_m_s: 1, north_m_s: 0, })),
    periodic=true,
  )
  let track = g.trace({ lon: 179.99, lat: 60, }, 0, setup(6))
  assert_eq(track.status, "complete")
  assert_eq(track.points.length(), 7)
  assert_eq(track.elapsed_s, 3600.0)
  let p = track.points[6]
  assert_true(
    (p.lon + 180.01 - 7200.0 / (@globe.RADIUS_M * RAD)).abs() < 1.0e-12,
  )
  assert_eq(p.lat, 60.0)
}

///|
test "linear acceleration integrates exactly and data coverage ends the run" {
  let g = Field::new(
    -1,
    -1,
    2,
    2,
    2,
    2,
    [0, 1200],
    Array::makei(8, i => {
      Some(Vector::{ east_m_s: (i / 4).to_double(), north_m_s: 0, })
    }),
  )
  let track = g.trace({ lon: 0, lat: 0, }, 0, setup(3), slip={
    east_m_s: 0.5,
    north_m_s: 0,
  })
  assert_eq(track.status, "no_data")
  assert_eq(track.elapsed_s, 1200.0)
  assert_true(
    (track.points[2].lon * @globe.RADIUS_M * RAD - 1200).abs() < 1.0e-8,
  )
  assert_eq(
    g.trace({ lon: 0, lat: 0, }, 0, { ..setup(1), dt_s: 1300, }).status,
    "step_limit",
  )
}

///|
test "a failed stage cannot advance through a missing neighbor" {
  let cell : Vector? = Some({ east_m_s: 1, north_m_s: 0, })
  let g = Field::new(0, 0, 1, 1, 2, 2, [0], [cell, None, cell, None])
  let track = g.trace({ lon: 0, lat: 0, }, 0, setup(2))
  assert_eq(track.status, "no_data")
  assert_eq(track.points.length(), 1)
  assert_eq(
    g.trace({ lon: 0, lat: 0, }, 0, { ..setup(1), dt_s: 86400, }, slip={
      east_m_s: 1,
      north_m_s: 0,
    }).status,
    "step_limit",
  )
  assert_true(!{ ..setup(1), diffusivity_m2_s: -1, }.valid())
  assert_true(!setup(8193).valid())
}

///|
test "uniform diffusion is repeatable with radial mean square displacement 4 K dt" {
  let f = Field::new(-1, -1, 2, 2, 2, 2, [0], Array::make(4, vec(0)))
  let start : Position = { lon: 0, lat: 0, }
  let mut sum = 0.0
  let mut east = 0.0
  for i in 0..<1024 {
    let r = { ..setup(1), seed: i, diffusivity_m2_s: 10, }
    let p = f.trace(start, 0, r).points[1]
    if i == 0 {
      assert_eq(f.trace(start, 0, r).points[1].lon, p.lon)
    }
    let k = @globe.RADIUS_M * RAD
    sum += k * k * (p.lon * p.lon + p.lat * p.lat)
    east += k * p.lon
  }
  assert_true((sum / 1024 / 24000 - 1).abs() < 0.1)
  assert_true((east / 1024).abs() < 12)
}
