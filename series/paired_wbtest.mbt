///|
test "unfittable windows retain null paired scores and losses use equal hours" {
  let text =
    #|{"metadata":{"id":"test"},"data":[
    #|{"t":"2024-01-29 22:00","v":"1","f":"0,0"},
    #|{"t":"2024-03-08 21:00","v":"2","f":"0,0"}]}
  let r = compare_terms(text, true)
  assert_true(
    r[0]
    is {
      "weeks": Number(1, ..),
      "paired": {
        "hours": Number(0, ..),
        "rmse7_m": Null,
        "rmse12_m": Null,
        ..
      },
      "full_fit": Null,
      ..
    },
  )
  assert_true(r[1] is { "fit7": False, "fit12": False, .. })
  let m = PairedErrors::empty()
  m.add(3, 0)
  m.add(-4, 2)
  guard m.report()
    is {
      "hours": Number(2, ..),
      "rmse7_m": Number(x, ..),
      "rmse12_m": Number(y, ..),
      ..
    } else {
    fail("score")
  }
  assert_true(
    (x - 12.5.sqrt()).abs() < 1.0e-12 && (y - 2.0.sqrt()).abs() < 1.0e-12,
  )
}
