///|
test "volume polynomial has 75 coefficients and a consistent hydrostatic integral" {
  let mut count = 0
  for plane in volume_litres {
    for row in plane {
      count += row.length()
    }
  }
  assert_eq(count, 75)
  for p in [0.0, 1000.0, 5000.0, 10000.0] {
    let (_, dh) = enthalpy(p)
    let r = state(35.16504, 0, p).unwrap()
    assert_true((dh * r.rho_kg_m3 - 10000.0).abs() < 1.0e-9)
    assert_true(
      r.sigma0_kg_m3 == state(35.16504, 0, 0).unwrap().rho_kg_m3 - 1000,
    )
  }
}

///|
test "thermal and saline coefficients and sound speed match density differences" {
  let r = state(35, 10, 500).unwrap()
  let dt = state(35, 10.001, 500).unwrap().rho_kg_m3 -
    state(35, 9.999, 500).unwrap().rho_kg_m3
  let ds = state(35.001, 10, 500).unwrap().rho_kg_m3 -
    state(34.999, 10, 500).unwrap().rho_kg_m3
  let dp = state(35, 10, 500.1).unwrap().rho_kg_m3 -
    state(35, 10, 499.9).unwrap().rho_kg_m3
  assert_true((r.alpha + dt / (0.002 * r.rho_kg_m3)).abs() < 1.0e-11)
  assert_true((r.beta - ds / (0.002 * r.rho_kg_m3)).abs() < 1.0e-11)
  assert_true((r.speed_m_s - (2000.0 / dp).sqrt()).abs() < 1.0e-5)
}

///|
test "non-finite values and out-of-range inputs are rejected" {
  for invalid in [0.0 / 0.0, 1.0 / 0.0, -100.0, 10001.0] {
    assert_true(state(invalid, 10, 100) is None)
    assert_true(state(35, invalid, 100) is None)
    assert_true(state(35, 10, invalid) is None)
  }
  assert_true(state(35, -5, 0) is None)
  assert_true(state(43, 0, 0) is None)
}

///|
test "the input guard includes the endpoint of the absolute salinity range" {
  assert_true(state(42, 10, 100) is Some(_))
  assert_true(state(42.5, 10, 100) is None)
  assert_true(state(-0.01, 10, 100) is None)
  assert_true(state(0, 10, 100) is Some(_))
}
