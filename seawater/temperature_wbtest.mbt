///|
fn check_temperatures(
  sa : Double,
  t : Double,
  p : Double,
  expected_pt : Double,
  expected_ct : Double,
) -> Unit raise {
  guard potential_temperature_0(sa, t, p) is Some(pt) else {
    fail("missing potential temperature")
  }
  guard conservative_temperature(sa, t, p) is Some(ct) else {
    fail("missing Conservative Temperature")
  }
  assert_true((pt - expected_pt).abs() < 1.0e-10)
  assert_true((ct - expected_ct).abs() < 1.0e-10)
}

///|
test "zero sea pressure preserves in-situ temperature as potential temperature" {
  for sa in [0.0, 8.25, 35.16504, 42.0] {
    for t in [-3.0, 0.0, 17.125, 40.0] {
      assert_eq(potential_temperature_0(sa, t, 0), Some(t))
    }
  }
}

///|
// Synthetic anchors evaluated by direct high-precision Gibbs summation.
test "a mid-water parcel at fractional pressure and salinity" {
  check_temperatures(
    31.125, 13.75, 3750.25, 13.170353412741282, 13.24982941689436,
  )
}

///|
test "fresh water and the limit of vanishing salt" {
  check_temperatures(0, 9.5, 1450.5, 9.403916364720176, 9.924667722928755)
  check_temperatures(1.0e-14, 9.5, 1450.5, 9.403916364720176, 9.924667722928755)
  check_temperatures(0, 40, 0, 40, 41.98943163458834)
}

///|
test "the corners of the numerical envelope are not clamped on output" {
  check_temperatures(0, -3, 10000, -3.3044067394760477, -3.4825375298581682)
  check_temperatures(42, 40, 10000, 36.86455688715201, 36.541326793761314)
  check_temperatures(35, 0, 10000, -1.0974012041446672, -1.095467268897575)
}

///|
test "surface enthalpy is the same along a fixed-salinity isentrope" {
  for sa in [0.0, 22.6, 34.2, 42.0] {
    for t in [2.0, 17.75, 36.0] {
      for p in [0.25, 200.0, 1700.75, 5000.0, 10000.0] {
        guard potential_temperature_0(sa, t, p) is Some(pt) else {
          fail("no potential temperature")
        }
        guard conservative_temperature(sa, pt, 0) is Some(surface) else {
          fail("no surface value")
        }
        guard conservative_temperature(sa, t, p) is Some(direct) else {
          fail("no in-situ value")
        }
        assert_true((direct - surface).abs() < 1.0e-10)
      }
    }
  }
}

///|
test "reject invalid salinity, temperature, pressure and missing values" {
  for
    (s, t, p) in [
      (-0.001, 10.0, 0.0),
      (42.001, 10.0, 0.0),
      (35.0, -3.001, 5.0),
      (35.0, 40.001, 5.0),
      (35.0, 0.0, -0.001),
      (35.0, 0.0, 10000.1),
      (35.0, 99999.0, 200.0),
    ] {
    assert_true(conservative_temperature(s, t, p) is None)
    assert_true(potential_temperature_0(s, t, p) is None)
  }
  for bad in [0.0 / 0.0, -1.0 / 0.0, 1.0 / 0.0] {
    for (s, t, p) in [(bad, 10.0, 100.0), (35.0, bad, 100.0), (35.0, 10.0, bad)] {
      assert_true(conservative_temperature(s, t, p) is None)
      assert_true(potential_temperature_0(s, t, p) is None)
    }
  }
}
