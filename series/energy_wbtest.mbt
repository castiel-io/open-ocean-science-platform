///|
test "resource density uses the cube of each speed and a chosen air density" {
  assert_eq(wind_density(0), Some(0.0))
  assert_eq(wind_density(10, air_kg_m3=1.2), Some(600.0))
  assert_eq(wind_density(20), Some(4900.0))
  assert_true(wind_density(99) is None)
  assert_true(wind_density(-1) is None)
  assert_true(wind_density(10, air_kg_m3=0.0 / 0.0) is None)
}

///|
test "deep water limit and finite depth spectrum" {
  let v : Array[Double?] = Array::make(47, Some(0))
  v[0] = None
  assert_eq(wave_power(v), Some(0.0))
  v[14] = Some(25)
  let deep = wave_power(v).unwrap()
  assert_true(
    (deep - 1025.0 * 9.80665 * 9.80665 * 0.25 / 1.2566370614359172).abs() <
    1.0e-9,
  )
  assert_true((wave_power(v, depth_m=3000).unwrap() - deep).abs() < 1.0e-9)
  let shelf = wave_power(v, depth_m=20).unwrap()
  assert_true(
    (shelf - 1025.0 * 9.80665 * 0.25 * 9.271612120563196).abs() < 1.0e-7,
  )
  assert_true(wave_power(v, depth_m=0) is None)
  v[2] = None
  assert_true(wave_power(v) is None)
  assert_true(wave_power([]) is None)
}

///|
test "missing wind reports do not dilute the mean" {
  let header = "#YY MM DD hh mm WDIR WSPD GST WVHT DPD APD MWD PRES ATMP WTMP DEWP VIS TIDE\n#yr mo dy hr mn degT m/s m/s m sec sec degT hPa degC degC degC mi ft\n"
  let tail = " 99 99 99 99 999 1010 15 14 8 99 99"
  let s = header +
    "2024 01 01 00 00 120 10" +
    tail +
    "\n2024 01 01 00 10 120 99" +
    tail
  let rows = analyze("wind-power", [s], true)
  assert_eq(rows.length(), 3)
  assert_eq(field(rows[0], "valid"), Json(1))
  assert_eq(field(rows[0], "mean"), Json(612.5))
  assert_eq(field(rows[2], "power"), Json::null())
  rejects(() => {
    ignore(
      analyze("wind-power", [s.replace_all(old="120 10", new="120 -1")], false),
    )
  })
}
