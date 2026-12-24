///|
test "wave diagnostics restrict the depth slab without filling a skipped layer" {
  let a = mock_profile("12345", 1, 35)
  let gap = { ..a, levels: a.levels.filter(l => l.index != 3), }
  let u = Some(site_cast(a, gap=true))
  let w = wave_settings("10,120,2")
  assert_true(
    wave_row(gap, u, w) is { "status": String("gap"), "modes": Array([]), .. },
  )
  assert_true(
    wave_row(a, None, w)
    is { "status": String("no_data"), "modes": Array([]), .. },
  )
  assert_true(
    wave_row(a, Some(site_cast(a)), { ..w, bottom_m: 300, })
    is { "status": String("outside"), .. },
  )
  let r = wave_row(gap, u, { ..w, bottom_m: 70, })
  assert_true(
    r
    is {
      "status": String("ok"),
      "layers": Number(2, ..),
      "modes": Array([_, _]),
      "common_upper_rad_s": Number(_, ..),
      ..
    },
  )
  for raw in ["10,0,1", "-10,0,2", "0,1,9", "0,1,1.5", "0,100,NaN"] {
    assert_true((Some(wave_settings(raw)) catch { _ => None }) is None)
  }
}
