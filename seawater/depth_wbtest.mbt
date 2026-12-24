///|
test "reference depth, sea level and latitude symmetry" {
  guard depth_m(1000, 0) is Some(equator) && depth_m(1000, 90) is Some(pole) else {
    fail("depth")
  }
  assert_true((equator - 992.11738902).abs() < 1.0e-8)
  assert_true(equator > pole)
  assert_true(depth_m(1000, -90) == Some(pole))
  assert_true(depth_m(0, 45) == Some(0.0))
}

///|
test "pressure and depth round trips across hemispheres" {
  for lat in [-90.0, -35.0, 0.0, 65.0, 90.0] {
    let mut previous = -1.0
    for p in [0.0, 1.0e-9, 1.0, 10.0, 500.0, 1500.0, 4000.0, 8000.0, 12000.0] {
      guard depth_m(p, lat) is Some(z) && pressure_dbar(z, lat) is Some(q) else {
        fail("round trip")
      }
      assert_true(z > previous)
      assert_true((p - q).abs() < 1.0e-9)
      previous = z
    }
  }
}

///|
test "reject invalid latitude, depth, pressure and non-finite values" {
  for bad in [-1.0, 12001.0, 0.0 / 0.0, 1.0 / 0.0] {
    assert_true(depth_m(bad, 0) is None)
    assert_true(pressure_dbar(bad, 0) is None)
  }
  for bad in [91.0, -91.0, 0.0 / 0.0] {
    assert_true(depth_m(50, bad) is None)
    assert_true(pressure_dbar(50, bad) is None)
  }
  assert_true(pressure_dbar(11600, 90) is None)
}
