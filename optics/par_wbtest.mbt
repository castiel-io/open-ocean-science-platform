///|
fn cast() -> Array[OpticalPoint] {
  Array::makei(31, i => {
    depth_m: i.to_double(),
    value: 100 * @math.exp(-0.2 * i.to_double()),
    split: false,
  })
}

///|
test "observed bracket, not the upper fit, controls depth" {
  let p = cast()
  let c : Array[OpticalPoint] = [
    { depth_m: 21, value: 1, split: false, },
    { depth_m: 22.5, value: 2, split: false, },
    { depth_m: 24, value: 2, split: false, },
  ]
  let s = analyze_par(p, c).unwrap()
  assert_true(
    (s.one_percent_m.unwrap() - @math.ln(100.0) / 0.2).abs() < 1.0e-10,
  )
  assert_true((s.peak_percent.unwrap() - 100 * @math.exp(-4.5)).abs() < 1.0e-10)
  assert_eq(s.bracket, Some(24))
  assert_eq(s.peak, Some(1))
  assert_false(s.edge)
  p[23] = { ..p[23], value: 0.8, }
  let t = analyze_par(p, c).unwrap()
  assert_eq(t.bracket, Some(23))
  assert_true(t.mean_kd.unwrap() > t.upper_kd.unwrap())
  p[23] = { ..p[23], split: true, }
  let gap = analyze_par(p, c).unwrap()
  assert_eq(gap.status, "gap")
  assert_true(gap.offset_m is None && gap.peak_par is None)
  let edge = analyze_par(p, [c[0]]).unwrap()
  assert_true(edge.edge && edge.peak_par == Some(p[21].value))
}

///|
test "no extrapolation across sparse, weak, reversed or incomplete casts" {
  let p = cast()
  assert_true(analyze_par([], []) is None)
  assert_true(analyze_par(p, [p[1], p[1]]) is None)
  assert_true(analyze_par(p, [], fit_m=1) is None)
  assert_eq(
    analyze_par(p.filter(v => v.depth_m > 2), []).unwrap().status,
    "deep_start",
  )
  assert_eq(
    analyze_par(p.filter(v => v.depth_m < 20), []).unwrap().status,
    "short",
  )
  assert_eq(
    analyze_par(p.map(v => { ..v, value: v.value / 10, }), []).unwrap().status,
    "reference",
  )
  assert_eq(
    analyze_par(p.map(v => { ..v, value: 1.0, }), []).unwrap().status,
    "slope",
  )
  p[3] = { ..p[3], value: 0.01, }
  assert_eq(analyze_par(p, []).unwrap().status, "scatter")
  p[3] = { ..p[3], split: true, }
  assert_eq(analyze_par(p, []).unwrap().status, "coverage")
  p[3] = { ..p[3], value: 0, }
  assert_true(analyze_par(p, []) is None)
}
