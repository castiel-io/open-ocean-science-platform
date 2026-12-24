///|
test "extended fits recover extra amplitudes and forecast on unseen hours" {
  fn sample(i : Int32) -> Sample {
    let h = i.to_double()
    let r = h * 3.141592653589793 / 180.0
    {
      hours: h,
      level_m: 1.0 +
      0.21 * @math.cos(57.423832 * r) -
      0.11 * @math.sin(58.984104 * r) +
      0.07 * @math.sin(60 * r) +
      0.31 * @math.cos(44.025173 * r) +
      0.14 * @math.sin(86.95232 * r),
    }
  }
  let train = Array::makei(768, sample).filter(s => s.hours != 414.0)
  let hold = Array::makei(168, i => sample(i + 768))
  let a = fit(train).unwrap()
  let b = fit_extended(train).unwrap()
  assert_eq(a.amplitudes().length(), 7)
  assert_eq(b.amplitudes().length(), 12)
  for i, v in [0.21, 0.11, 0.07, 0.31, 0.14] {
    assert_true((b.amplitudes()[i + 7].1 - v).abs() < 1.0e-10)
  }
  assert_true(evaluate(a, hold).unwrap().rmse_m > 0.1)
  assert_true(evaluate(b, hold).unwrap().rmse_m < 1.0e-10)
  assert_true(fit_extended([]) is None)
}
