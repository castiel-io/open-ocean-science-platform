///|
fn cast(n : Int32, samples : Array[PairedSample?]) -> Cast {
  {
    wmo: "1234567",
    cycle: n,
    direction: "A",
    juld: n.to_double(),
    lon: 0,
    lat: 0,
    samples,
  }
}

///|
test "align asynchronous depths, reverse files and integrate by length" {
  let a = cast(1, [
    water(0, 4, 20, 25),
    water(4, 0, 16, 27),
    water(6, 2, 15, 28),
  ])
  let b = cast(2, [
    water(1, 1, 21, 25),
    water(3, 1, 19, 26),
    water(5, 1, 17, 27),
  ])
  let c = compare_cycles(b, a).unwrap()
  assert_eq(c.common_m, 40.0)
  assert_eq(c.days, 1.0)
  assert_eq(c.distance_km, 0.0)
  assert_eq(c.mean_delta_mg_l, Some(-0.25))
  let s = c.spans[0]
  assert_eq(s.rows.length(), 4)
  assert_eq(s.rows[0].earlier.upper, 0)
  assert_eq(s.rows[0].earlier.lower, 4)
  assert_eq(s.rows[0].earlier.oxygen_mg_l, 3.0)
  assert_eq(s.earlier.coverage.layers[0].top_m, Some(20.0))
  assert_eq(s.earlier.coverage.layers[0].bottom_m, None)
  assert_true(s.earlier.thermocline is None)
  assert_eq(s.later.thermocline.unwrap().upper_index, 1)
}

///|
test "reject unrelated casts and distinguish no common interval" {
  let a = cast(1, [water(0, 3, 18, 24), water(1, 2, 16, 26)])
  let b = cast(2, [water(1, 1, 16, 26), water(2, 0, 15, 28)])
  assert_true(compare_cycles(a, a) is None)
  assert_true(compare_cycles(a, { ..b, wmo: "7654321", }) is None)
  assert_true(compare_cycles(a, { ..b, direction: "D", }) is None)
  assert_true(compare_cycles(a, { ..b, juld: 0, }) is None)
  assert_true(
    compare_cycles(a, { ..b, samples: [b.samples[1], b.samples[0]], }) is None,
  )
  let c = compare_cycles(a, b).unwrap()
  assert_true(c.spans.is_empty())
  assert_eq(c.mean_delta_mg_l, None)
}

///|
test "no integration through QC breaks or excessive spacing" {
  let a = cast(1, [
    water(0, 3, 12, 25),
    water(2, 3, 10, 26),
    None,
    water(3, 2, 9, 27),
    water(4, 2, 8, 28),
  ])
  let b = cast(2, [
    water(0, 1, 10, 24),
    water(2, 1, 8, 25),
    water(3, 3, 7, 26),
    water(4, 3, 6, 27),
  ])
  let c = compare_cycles(a, b).unwrap()
  assert_eq(c.spans.length(), 2)
  assert_eq(c.common_m, 30.0)
  assert_eq(c.mean_delta_mg_l, Some(-1.0))
  assert_eq(compare_cycles(a, b, max_gap_m=15).unwrap().common_m, 10.0)
}
