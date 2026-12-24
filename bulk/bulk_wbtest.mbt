///|
test "two complete rows reproduce the scalar seawater equations in order" {
  let rows = [(34.0, 16.0, 125.0, 42.0), (36.0, 2.0, 3500.0, -54.0)]
  assert_eq(open_batch(2), 2)
  for i, (sa, t, p, y) in rows {
    assert_eq(append_sample(sa, t, p, y), i + 1)
  }
  assert_true(field_value(0).is_nan())
  assert_eq(solve_batch(), 2)
  for i, (sa, t, p, y) in rows {
    let ct = @seawater.conservative_temperature(sa, t, p).unwrap()
    let w = @seawater.state(sa, ct, p).unwrap()
    let z = @seawater.depth_m(p, y).unwrap()
    for
      j, v in [ct, w.rho_kg_m3, w.sigma0_kg_m3, w.speed_m_s, w.alpha, w.beta, z] {
      assert_eq(field_value(i * 7 + j), v)
    }
  }
  assert_true(field_value(-1).is_nan() && field_value(14).is_nan())
  close_batch()
  assert_true(field_value(0).is_nan())
}

///|
test "a bad row wipes all results and the next batch can start cleanly" {
  for
    (sa, t, p, y) in [
      (35.0, 1.0, 0.0, 91.0),
      (-1.0, 1.0, 0.0, 1.0),
      (35.0, 0.0 / 0.0, 1.0, 1.0),
      (35.0, 1.0, 10001.0, 0.0),
    ] {
    assert_eq(open_batch(3), 3)
    assert_eq(append_sample(35, 10, 0, 0), 1)
    assert_eq(append_sample(sa, t, p, y), 2)
    assert_eq(append_sample(35, 11, 80, 0), 3)
    assert_eq(solve_batch(), -2)
    assert_true(field_value(0).is_nan())
    assert_eq(append_sample(35, 10, 10, 10), 0)
  }
  assert_eq(open_batch(1), 1)
  assert_eq(append_sample(34, 5, 60, 0), 1)
  assert_eq(solve_batch(), 1)
  assert_true(field_value(3) > 1400)
  assert_eq(solve_batch(), 0)
  assert_true(field_value(3).is_nan())
}

///|
test "capacity, incomplete input and out of sequence writes" {
  for n in [-1, 0, 4097, 2147483647] {
    assert_eq(open_batch(n), 0)
  }
  assert_eq(open_batch(1), 1)
  assert_eq(append_sample(35, 2, 300, 12), 1)
  assert_eq(append_sample(35, 2, 300, 12), 0)
  assert_eq(solve_batch(), 0)
  assert_eq(open_batch(2), 2)
  assert_eq(append_sample(35, 2, 300, 12), 1)
  assert_eq(solve_batch(), 0)
  assert_eq(open_batch(4096), 4096)
  for i in 0..<4096 {
    assert_eq(append_sample(35, 2, 300, 12), i + 1)
  }
  assert_eq(solve_batch(), 4096)
  assert_true(field_value(28671) > 0 && field_value(28672).is_nan())
  close_batch()
  close_batch()
}
