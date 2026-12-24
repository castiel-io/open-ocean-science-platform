///|
fn wave_series(records : Array[(String, String)]) -> String {
  let lines = records.map(fn(pair) {
    let (stamp, height) = pair
    "\{stamp} 1 1 1 \{height} 99.00 99.00 999 1 1 1 1 1 1"
  })
  buoy_header() + lines.join("\n")
}

///|
test "missing weather slots preserve half-hour wave runs but longer gaps split them" {
  let input = wave_series([
    ("2024 02 29 23 40", "3.0"),
    ("2024 02 29 23 50", "99.00"),
    ("2024 03 01 00 00", "99.00"),
    ("2024 03 01 00 10", "3.0"),
    ("2024 03 01 00 41", "3.0"),
    ("2024 03 01 01 11", "3.0"),
  ])
  let rows = wave_events(input, true)
  assert_eq(rows.length(), 3)
  assert_true(
    rows[0]
    is {
      "count": Number(6, ..),
      "valid_count": Number(4, ..),
      "event_count": Number(2, ..),
      "qualifying_count": Number(4, ..),
      "threshold_m": Number(3, ..),
      "peak_utc": String("2024-02-29 23:40"),
      ..
    },
  )
  assert_true(
    rows[1]
    is {
      "start_utc": String("2024-02-29 23:40"),
      "end_utc": String("2024-03-01 00:10"),
      "samples": Number(2, ..),
      "span_min": Number(30, ..),
      ..
    },
  )
  assert_eq(field(rows[0], "longest"), rows[1])
  assert_eq(wave_events(input, false), [rows[0]])
}

///|
test "nearest rank includes ties and a lower valid height breaks the run" {
  let pairs = [
    ("2024 01 01 00 00", "5"),
    ("2024 01 01 00 10", "1"),
    ("2024 01 01 00 20", "5"),
    ("2024 01 01 00 30", "6"),
  ]
  for h in 1..<=16 {
    let hour = if h < 10 { "0\{h}" } else { "\{h}" }
    pairs.push(("2024 01 01 \{hour} 00", "1"))
  }
  let rows = wave_events(wave_series(pairs), true)
  assert_true(
    rows[0]
    is {
      "threshold_m": Number(5, ..),
      "valid_count": Number(20, ..),
      "qualifying_count": Number(3, ..),
      "event_count": Number(2, ..),
      "peak_m": Number(6, ..),
      "peak_utc": String("2024-01-01 00:30"),
      ..
    },
  )
  assert_true(
    rows[1] is { "span_min": Number(0, ..), "samples": Number(1, ..), .. },
  )
  assert_eq(field(rows[0], "longest"), rows[2])
  ignore(pairs.pop())
  let shorter = wave_events(wave_series(pairs), true)
  assert_true(
    shorter[0]
    is { "threshold_m": Number(6, ..), "qualifying_count": Number(1, ..), .. },
  )
}

///|
test "absence of valid heights differs from a zero-height sample" {
  let absent = wave_events(wave_series([("2024 01 01 00 10", "99.00")]), true)
  assert_true(
    absent
    is [
      {
        "valid_count": Number(0, ..),
        "event_count": Number(0, ..),
        "longest": Null,
        "threshold_m": Null,
        "peak_m": Null,
        "peak_utc": Null,
        ..
      },
    ],
  )
  let zero = wave_events(wave_series([("2024 01 01 00 10", "0.00")]), true)
  assert_true(
    zero[0]
    is {
      "valid_count": Number(1, ..),
      "event_count": Number(1, ..),
      "threshold_m": Number(0, ..),
      "peak_m": Number(0, ..),
      ..
    },
  )
}

///|
test "events require valid NDBC data throughout" {
  let row = ("2024 01 01 00 10", "1")
  for
    bad in [
      wave_series([row, row]),
      wave_series([row, ("2024 01 01 00 40", "-1")]),
      wave_series([row]) + "\ntruncated",
      "period_s,depth_m,height_m\n8,30,2",
    ] {
    rejects(() => ignore(wave_events(bad, true)))
  }
}
