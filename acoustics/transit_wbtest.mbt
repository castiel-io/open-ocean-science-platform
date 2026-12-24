///|
fn sample(i : Int32, z : Double, c : Double) -> Sample {
  { level: i, depth_m: z, speed_m_s: c, }
}

///|
test "an interior path in a uniform column has zero bias" {
  let ps = [sample(0, 0, 1500), sample(1, 100, 1500), sample(2, 200, 1500)]
  guard vertical(ps, 25, 175) is Some(t) else { fail("no transit") }
  assert_eq(t.one_way_s, 0.1)
  assert_eq(t.two_way_s, 0.2)
  assert_eq(t.effective_speed_m_s, 1500.0)
  assert_eq(t.bias_at_1500_m, 0.0)
}

///|
test "linear speed has a logarithmic transit time, independent of direction" {
  for (a, b) in [(1200.0, 1900.0), (1900.0, 1200.0)] {
    guard vertical([sample(0, 0, a), sample(1, 100, b)], 0, 100) is Some(t) else {
      fail("no transit")
    }
    // log(1900/1200) / 7
    assert_true((t.one_way_s - 0.06564747562549145).abs() < 1.0e-14)
  }
}

///|
test "nearly constant speeds and clipped endpoints" {
  let ps = [sample(0, 0, 1500), sample(1, 100, 1500.0000000001)]
  guard vertical(ps, 10, 80) is Some(t) else { fail("no transit") }
  assert_true((t.one_way_s - 70.0 / 1500.0).abs() < 1.0e-14)
}

///|
test "a gap outside the path is harmless, never bridge one inside it" {
  let ps = [
    sample(0, 0, 1500),
    sample(1, 100, 1500),
    sample(3, 150, 1500),
    sample(4, 250.1, 1500),
  ]
  assert_true(vertical(ps, 0, 100) is Some(_))
  assert_true(vertical(ps, 0, 101) is None)
  assert_true(vertical(ps, 150, 250) is None)
  assert_true(vertical(ps, -1, 100) is None)
  assert_true(vertical(ps, 10, 10) is None)
  assert_true(vertical(ps, 0, 300) is None)
}

///|
test "reject malformed, unsorted and non-finite inputs" {
  assert_true(minimum([]) is None)
  assert_true(minimum([sample(0, 1, 0.0 / 0.0)]) is None)
  assert_true(minimum([sample(0, 1.0 / 0.0, 1500)]) is None)
  assert_true(minimum([sample(0, 0, 99999)]) is None)
  assert_true(minimum([sample(0, 1, 1500), sample(1, 1, 1501)]) is None)
  assert_true(minimum([sample(1, 1, 1500), sample(0, 2, 1501)]) is None)
}

///|
test "a tied minimum chooses the shallower observed level" {
  let ps = [sample(0, 0, 1510), sample(1, 50, 1500), sample(2, 100, 1500)]
  guard minimum(ps) is Some(p) else { fail("no minimum") }
  assert_eq(p.level, 1)
}
