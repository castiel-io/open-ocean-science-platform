///|
fn water(i : Int32, o : Double, t : Double, s : Double) -> PairedSample? {
  Some({
    sample: { index: i, depth_m: i.to_double() * 10, oxygen_mg_l: o, },
    ct_c: t,
    sigma0_kg_m3: s,
  })
}

///|
test "use metres, keep source indices, choose shallow ties and signed offsets" {
  let g = structure([
      water(0, 3, 20, 24),
      water(2, 1, 16, 25),
      water(3, 2, 14, 27),
      water(7, 4, 9, 28),
    ]).unwrap()[0]
  let t = g.thermocline.unwrap()
  let d = g.pycnocline.unwrap()
  assert_eq(t.upper_index, 0)
  assert_eq(t.lower_index, 2)
  assert_eq(t.mid_m, 10.0)
  assert_eq(t.gradient, 0.2)
  assert_eq(t.oxygen_mg_l, 2.0)
  assert_false(t.hypoxic)
  assert_eq(t.minimum_offset_m, 10.0)
  assert_eq(d.upper_index, 2)
  assert_eq(d.lower_index, 3)
  assert_eq(d.gradient, 0.2)
  assert_true(d.hypoxic)
  assert_eq(d.minimum_offset_m, -5.0)
}

///|
test "never bridge rejections or gaps, and skip inversions" {
  let g = structure([
    water(0, 0, 22, 21),
    None,
    water(2, 4, 15, 25),
    water(3, 3, 16, 24),
    water(10, 2, 8, 28),
    water(11, 3, 6, 28),
  ]).unwrap()
  assert_eq(g.length(), 3)
  for s in g {
    assert_true(s.pycnocline is None)
  }
  assert_true(g[0].thermocline is None)
  assert_true(g[1].thermocline is None)
  let t = g[2].thermocline.unwrap()
  assert_eq(t.minimum_offset_m, -5.0)
  assert_eq(t.top_m, 100.0)
  assert_eq(t.bottom_m, 110.0)
}

///|
test "changing threshold preserves the peaks, changing spacing can split them" {
  let s = [water(1, 2, 10, 26), water(3, 3, 10, 27)]
  let g = structure(s, threshold_mg_l=3, max_gap_m=20).unwrap()[0]
  assert_true(g.thermocline is None)
  assert_true(g.pycnocline.unwrap().hypoxic)
  assert_false(structure(s).unwrap()[0].pycnocline.unwrap().hypoxic)
  assert_eq(structure(s, max_gap_m=19).unwrap().length(), 2)
  assert_true(structure([None]).unwrap().is_empty())
  assert_true(structure([water(0, 1, 0.0 / 0.0, 25)]) is None)
  assert_true(structure([water(0, 1, 10, 1.0 / 0.0)]) is None)
  assert_true(structure([s[1], None, s[0]]) is None)
}
