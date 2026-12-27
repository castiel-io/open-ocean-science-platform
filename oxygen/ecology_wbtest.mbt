///|
fn eco_point(i : Int32) -> PairedSample? {
  let z = i.to_double()
  Some({
    sample: { index: i, depth_m: z, oxygen_mg_l: 5.0 - z, },
    ct_c: 22.0 - z,
    sigma0_kg_m3: 24.0 + z,
  })
}

///|
fn pigment(i : Int32, x : Double) -> Pigment {
  { index: i, mg_m3: x, error_mg_m3: 0.1, }
}

///|
test "joint structure uses matched depths, trapezoids and first maximum" {
  let rows = [eco_point(0), eco_point(1), eco_point(2), eco_point(5)]
  let c = [pigment(0, 0), pigment(2, 1), pigment(5, 1)]
  let a = ecology(rows, c, []).unwrap()[0]
  assert_eq(a.peak.sample.index, 2)
  assert_false(a.edge)
  assert_eq(a.integral_mg_m2, Some(4.0))
  assert_eq(a.structure.thermocline.unwrap().mid_m, 1.0)
  assert_eq(a.structure.coverage.layers[0].top_m, Some(3.0))
}

///|
test "either rejection or large spacing splits both gradients and integrals" {
  let c = [pigment(0, 1), pigment(2, 2)]
  let rows = [eco_point(0), eco_point(2)]
  for
    groups in [
      ecology(rows, c, [1]),
      ecology(rows, c, [], max_gap_m=1),
      ecology([eco_point(0), None, eco_point(2)], c, []),
    ] {
    let g = groups.unwrap()
    assert_eq(g.length(), 2)
    assert_true(g[0].edge && g[1].edge)
    assert_true(g[0].structure.pycnocline is None)
    assert_true(g[1].integral_mg_m2 is None)
  }
}

///|
test "reject conflicting, unmatched and invalid pigment rows" {
  let rows = [eco_point(1)]
  assert_true(ecology(rows, [], []).unwrap().is_empty())
  assert_true(ecology(rows, [pigment(1, 1)], [1]) is None)
  assert_true(ecology(rows, [pigment(2, 1)], []) is None)
  assert_true(ecology(rows, [pigment(1, -1)], []) is None)
  assert_true(ecology(rows, [pigment(1, 1), pigment(1, 1)], []) is None)
}
