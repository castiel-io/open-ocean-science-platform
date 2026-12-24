///|
fn synthetic(h : Double) -> Sample {
  let r = h * 3.141592653589793 / 180.0
  let y = 1.5 +
    0.9 * @math.cos(r * 28.984104) +
    0.2 * @math.sin(r * 30.0) +
    0.12 * @math.cos(r * 15.041069) -
    0.1 * @math.sin(r * 28.43973) +
    0.25 * @math.cos(r * 13.943035) +
    0.05 * @math.sin(r * 13.398661) +
    0.03 * @math.cos(r * 57.96821)
  { hours: h, level_m: y, }
}

///|
test "fit all seven harmonics across time gaps" {
  let rows : Array[Sample] = []
  for i in 0..<960 {
    if i % 13 != 0 && (i < 200 || i > 240) {
      rows.push(synthetic(i.to_double()))
    }
  }
  guard fit(rows) is Some(m) else { fail("fit") }
  for t in [0.0, 215.25, 960.0, 1110.5] {
    guard predict(m, t) is Some(v) else { fail("prediction") }
    assert_true((v - synthetic(t).level_m).abs() < 1.0e-10)
  }
}

///|
test "evaluation uses prediction minus observation, including sign" {
  let training = Array::makei(720, fn(i) {
    Sample::{ hours: i.to_double(), level_m: 0.0, }
  })
  guard fit(training) is Some(model) else { fail("zero tide") }
  let held : Array[Sample] = [
    { hours: 720, level_m: 1, },
    { hours: 723, level_m: -3, },
  ]
  guard evaluate(model, held) is Some(e) else { fail("score") }
  assert_eq(e.count, 2)
  assert_eq(e.bias_m, 1.0)
  assert_eq(e.mae_m, 2.0)
  assert_eq(e.max_abs_m, 3.0)
  assert_eq(e.rmse_m, 5.0.sqrt())
}

///|
test "reject empty, short and aliased sampling" {
  assert_true(fit([]) is None)
  assert_true(fit(Array::makei(24, fn(i) { synthetic(i.to_double()) })) is None)
  assert_true(
    fit(Array::makei(60, fn(i) { synthetic(24.0 * i.to_double()) })) is None,
  )
  assert_true(
    fit(Array::makei(10, fn(i) { synthetic(100.0 * i.to_double()) })) is None,
  )
}

///|
test "reject duplicate or reversed time and invalid observations" {
  let rows = Array::makei(720, fn(i) { synthetic(i.to_double()) })
  rows[300] = rows[299]
  assert_true(fit(rows) is None)
  rows[300] = rows[305]
  assert_true(fit(rows) is None)
  rows[300] = { hours: 300, level_m: 0.0 / 0.0, }
  assert_true(fit(rows) is None)
  rows[300] = { hours: 300, level_m: 100, }
  assert_true(fit(rows) is None)
  rows[300] = { hours: 1.0 / 0.0, level_m: 2, }
  assert_true(fit(rows) is None)
}

///|
test "holdout cannot leak training data or contain invalid levels" {
  let rows = Array::makei(720, fn(i) { synthetic(i.to_double()) })
  guard fit(rows) is Some(m) else { fail("fit") }
  assert_true(evaluate(m, []) is None)
  assert_true(evaluate(m, [rows[719]]) is None)
  assert_true(evaluate(m, [synthetic(720), synthetic(720)]) is None)
  assert_true(evaluate(m, [{ hours: 725, level_m: 0.0 / 0.0, }]) is None)
  assert_true(predict(m, -1) is None)
  assert_true(predict(m, 1.0 / 0.0) is None)
  assert_true(predict(m, 0.0 / 0.0) is None)
  assert_true(predict(m, 1000000.0) is None)
}
