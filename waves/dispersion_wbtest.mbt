///|
test "finite depth and non-monotonic shoaling" {
  guard solve(10, 20, 0.2) is Some(w) else { fail("wave") }
  assert_true((w.wavelength_m - 121.20984403916934).abs() < 1.0e-10)
  assert_true((w.group_m_s - 9.271612120563196).abs() < 1.0e-11)
  guard shoal(10, 0.1, 200, 20) is Some(a) else { fail("20 m") }
  guard shoal(10, 0.1, 200, 2) is Some(b) else { fail("2 m") }
  assert_true(a < 0.1 && b > 0.1)
  assert_true((b - 0.13545587566825767).abs() < 1.0e-12)
}

///|
test "recover both limiting speeds" {
  guard solve(3600, 0.05, 0.0) is Some(s) else { fail("shallow") }
  guard solve(0.5, 12000, 0.0) is Some(d) else { fail("deep") }
  assert_true((s.group_m_s / (9.80665 * 0.05).sqrt() - 1.0).abs() < 1.0e-8)
  assert_eq(d.phase_m_s, 2.0 * d.group_m_s)
  assert_eq(d.energy_j_m2, 0.0)
}

///|
test "constant flux across depths, quadratic dependence on height" {
  guard solve(10, 200, 0.1) is Some(a) else { fail("initial") }
  guard solve(10, 200, 0.2) is Some(b) else { fail("double") }
  assert_eq(b.flux_w_m, 4.0 * a.flux_w_m)
  for z in [200.0, 100.0, 50.0, 20.0, 10.0, 5.0, 2.0] {
    guard shoal(10, 0.1, 200, z) is Some(h) else { fail("shoaling") }
    guard solve(10, z, h) is Some(w) else { fail("wave") }
    assert_true((w.flux_w_m - a.flux_w_m).abs() < 1.0e-10)
  }
}

///|
test "reject non-finite, dry, too steep or too high" {
  assert_true(solve(0.0 / 0.0, 20, 0) is None)
  assert_true(solve(10, 0, 0) is None)
  assert_true(solve(10, 20, -1) is None)
  assert_true(solve(1, 20, 1) is None)
  assert_true(shoal(10, 1, 200, 2) is None)
}
