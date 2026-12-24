///|
test "category multiples and a degenerate climatology" {
  assert_eq(severity(0.75, 0.5), 1)
  assert_eq(severity(1, 0.5), 2)
  assert_eq(severity(1.5, 0.5), 3)
  assert_eq(severity(2, 0.5), 4)
  assert_eq(severity(9, 0.5), 4)
  assert_eq(severity(1, 0), 0)
  assert_eq(severity(1, -0.2), 0)
}

///|
test "cold spells carry signed anomalies and span calendar boundaries" {
  let rows = daily_sst(
    "date,sst_c\n2023-12-29,17\n2023-12-30,16\n2023-12-31,14\n2024-01-01,12\n2024-01-02,10",
    false,
  )
  let years = [0, 0, 0, 1, 1]
  let output = []
  let counts = [TailCount::new(), TailCount::new()]
  let cycle = Array::make(365, Season::{ normal: 20, limit: 18, })
  assert_eq(tail_events(rows, cycle, true, years, counts, true, output), 1)
  assert_eq(counts[0].starts, 1)
  assert_eq(counts[1].starts, 0)
  assert_eq(counts[0].counts, [1, 1, 1, 0])
  assert_eq(counts[1].counts, [0, 0, 0, 2])
  assert_true(
    output[0]
    is {
      "peak_anomaly_c": Number(-10, ..),
      "cumulative_c_days": Number(-31, ..),
      "max_category": Number(4, ..),
      ..
    },
  )
}

///|
test "lower decile uses the same seasonal calendar" {
  let rows : Array[SeaDay] = []
  for i in 0..<365 {
    for j in 0..<30 {
      rows.push({ stamp: "", slot: i, day: 0, temp: Some(j.to_double()), })
    }
  }
  let cycle = seasonal_cycle(rows, cold=true)
  assert_true((at_day(cycle, -1).limit - 2.9).abs() < 1.0e-10)
}
