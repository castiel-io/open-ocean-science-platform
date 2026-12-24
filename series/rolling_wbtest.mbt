///|
test "held out jumps do not leak into the fit and holes do not shift the clock" {
  let rows : Array[Hour] = []
  for i in 0..<941 {
    if i == 2 {
      continue
    }
    let level = if i == 800 {
      None
    } else if i < 768 {
      Some(1.0)
    } else {
      Some(4.0)
    }
    rows.push({ tick: i, utc: "", level, })
  }
  let weeks = []
  let r = weekly_scores("A", rows, weeks, true)
  assert_true(
    r is { "evaluated": Number(167, ..), "tail_hours": Number(5, ..), .. },
  )
  guard weeks
    is [
      {
        "training": Number(767, ..),
        "errors": { "bias_m": Number(v, ..), .. },
        ..
      },
    ] else {
    fail("week")
  }
  assert_true((v + 3).abs() < 1.0e-10)
}

///|
test "sparse stations report an unavailable score rather than zero error" {
  let rows : Array[Hour] = [
    { tick: 10, utc: "", level: Some(2), },
    { tick: 945, utc: "", level: Some(2), },
  ]
  let out = []
  let report = weekly_scores("A", rows, out, true)
  assert_true(report is { "scored_weeks": Number(0, ..), "errors": Null, .. })
  assert_true(out is [{ "status": String("no_fit"), .. }])
  rows.pop() |> ignore
  rejects(() => ignore(weekly_scores("A", rows, out, true)))
  rejects(() => ignore(backtest([], false)))
}
