///|
let heat_header = "YEAR WO WOse NH NHse SH SHse\n"

///|
test "ZJ, endpoint changes and centred least squares use each depth's common years" {
  let a = heat_header +
    "1999.500 -2 0.1 -1 0 -1 0\n2000.500 1 0 1 0 0 0\n2001.500 3 0 1 0 2 0"
  let b = heat_header +
    "2000.500\t1 0 0 0 1 0\n2001.500 0 0 1 0 -1 0\n2002.500 1 0 1 0 0 0"
  let rows = analyze("heat", [a, b], true)
  assert_eq(rows.length(), 7)
  assert_true(
    rows[1] is { "world_zj": Number(-20, ..), "world_se_zj": Number(1, ..), .. },
  )
  guard rows[0] is { "layers": Array(layers), .. } else { fail("layers") }
  assert_true(
    layers[0]
    is {
      "common": { "world": { "slope_zj_year": Number(20, ..), .. }, .. },
      "all": { "world": { "change_zj": Number(50, ..), .. }, .. },
      ..
    },
  )
  assert_true(
    layers[1]
    is {
      "common": { "world": { "slope_zj_year": Number(-10, ..), .. }, .. },
      ..
    },
  )
  assert_eq(analyze("heat", [a, b], false), [rows[0]])
}

///|
test "reject invalid errors, dates, totals and short shared intervals" {
  let row = "2000.500 1 0 0 0 1 0\n"
  let a = heat_header + row + "2001.500 1 0 1 0 0 0"
  for
    last in [
      "2001.500 1 -1 1 0 0 0", "2001.000 1 0 1 0 0 0", "2001.500 1 0 1 0 1 0", "2000.500 1 0 1 0 0 0",
      "2002.500 1 0 1 0 0 0", "",
    ] {
    rejects(() => ignore(annual_table(heat_header + row + last)))
  }
  let b = heat_header + "1999.500 1 0 1 0 0 0\n" + row
  rejects(() => ignore(analyze("heat", [a, b], false)))
}
