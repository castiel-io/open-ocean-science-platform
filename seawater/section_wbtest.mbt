///|
test "exact hits are preserved on both sides of gaps" {
  let ps = [parcel(5, 10, 35, 10), parcel(7, 30, 34, 11), parcel(8, 200, 35, 8)]
  let cast = Section::new(ps, 0).unwrap()
  for p in ps {
    let z = depth_m(p.p_dbar, 0).unwrap()
    guard cast.at_depth(z) is Some(Sample(i, v)) else { fail("sample") }
    assert_eq(i, p.level)
    assert_eq(v.ct_c, p.ct_c)
  }
  assert_true(cast.at_depth(20) is Some(Gap))
  assert_true(cast.at_depth(100) is Some(Gap))
  assert_true(cast.at_depth(0) is Some(Outside))
  assert_true(cast.at_depth(201) is Some(Outside))
}

///|
test "use the endpoints of the requested interval for all five properties" {
  let cast = Section::new(
    [parcel(2, 0, 35, 15), parcel(3, 40, 35, 12), parcel(4, 60, 33, 8)],
    5,
  ).unwrap()
  let rows = cast.readings().to_array()
  let a = rows[1]
  let b = rows[2]
  let target = a.depth_m * 0.75 + b.depth_m * 0.25
  guard cast.at_depth(target) is Some(Linear(3, 4, v)) else {
    fail("interpolation")
  }
  assert_true(
    (v.ct_c - 11).abs() < 1.0e-11 && (v.sa_g_kg - 34.5).abs() < 1.0e-11,
  )
  for
    (x, y, z) in [
      (a.values.speed_m_s, b.values.speed_m_s, v.speed_m_s),
      (a.values.rho_kg_m3, b.values.rho_kg_m3, v.rho_kg_m3),
      (a.values.sigma0_kg_m3, b.values.sigma0_kg_m3, v.sigma0_kg_m3),
    ] {
    assert_true((0.75 * x + 0.25 * y - z).abs() < 1.0e-10)
  }
}

///|
test "invalid requests are distinct from out-of-coverage depths" {
  let a = parcel(0, 20, 35, 11)
  assert_true(Section::new([], 0) is None)
  assert_true(Section::new([a, a], 0) is None)
  assert_true(Section::new([a, parcel(1, 19, 35, 10)], 0) is None)
  assert_true(Section::new([a, parcel(0, 21, 35, 10)], 0) is None)
  assert_true(Section::new([a], 91) is None)
  let cast = Section::new([a], 0).unwrap()
  for bad in [-1.0, 0.0 / 0.0, 1.0 / 0.0] {
    assert_true(cast.at_depth(bad) is None)
  }
  assert_true(cast.at_depth(40) is Some(Outside))
}
