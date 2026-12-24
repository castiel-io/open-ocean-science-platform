///|
test "piecewise optical depth, transparent layer and column limit" {
  let layers : Array[Layer] = [
    { bottom_m: 5, kd_m_inv: 0.0, },
    { bottom_m: 10, kd_m_inv: 0.2, },
    { bottom_m: 40, kd_m_inv: 0.5, },
  ]
  let at = light(layers, 12).unwrap()
  assert_eq(at.optical_depth, 2.0)
  assert_true((at.transmittance - 0.1353352832366127).abs() < 1.0e-14)
  assert_true((at.one_percent_m.unwrap() - 17.21034037197618).abs() < 1.0e-12)
  assert_eq(light(layers, 0).unwrap().transmittance, 1.0)
  assert_true(light(layers, 41) is None)
  assert_true(light([layers[1], layers[0]], 4) is None)
  assert_true(light([{ bottom_m: 1, kd_m_inv: -0.1, }], 0) is None)
  assert_eq(light([layers[0]], 4).unwrap().one_percent_m, None)
}

///|
test "calendar matching, even median and no look ahead" {
  let xs : Array[Double?] = Array::make(60, Some(100))
  xs[0] = Some(1)
  xs[12] = Some(9)
  xs[24] = Some(2)
  xs[36] = Some(4)
  xs[48] = Some(6)
  xs[49] = None
  let result = screen(xs, 4, 2).unwrap()
  assert_eq(result[0].elevated, None)
  assert_eq(result[48].median_mg_m3, Some(3.0))
  assert_eq(result[48].elevated, Some(true))
  assert_eq(result[49].fold_change, None)
  assert_eq(result[50].elevated, Some(false))
  xs[0] = None
  assert_eq(screen(xs, 4, 2).unwrap()[48].elevated, None)
}

///|
test "sparse and zero references stay unknown" {
  let xs : Array[Double?] = Array::make(61, Some(0))
  xs[60] = Some(10)
  assert_eq(screen(xs, 5, 2).unwrap()[60].fold_change, None)
  xs[0] = None
  for i in 1..<5 {
    xs[i * 12] = Some(10)
  }
  assert_eq(screen(xs, 5, 2).unwrap()[60].fold_change, Some(1.0))
  xs[60] = Some(0.0 / 0.0)
  assert_true(screen(xs, 5, 2) is None)
  assert_true(screen([], 3, 2) is None)
}
