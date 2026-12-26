///|
fn point(i : Int32, value : Double) -> Sample? {
  Some({ index: i, depth_m: i.to_double() * 10, oxygen_mg_l: value, })
}

///|
test "crossings use depth and strict inequality, with separate minima" {
  let c = hypoxia([
    point(0, 4),
    point(2, 0),
    point(3, 1),
    point(4, 2),
    point(5, 1),
    point(6, 3),
  ]).unwrap()
  assert_eq(c.length(), 1)
  assert_eq(c[0].count, 6)
  assert_eq(c[0].minimum.index, 2)
  let l = c[0].layers
  assert_eq(l.length(), 2)
  assert_eq(l[0].top_m, Some(10.0))
  assert_eq(l[0].bottom_m, Some(40.0))
  assert_eq(l[0].thickness_m, Some(30.0))
  assert_eq(l[1].minimum.index, 5)
  assert_eq(l[1].top_m, Some(40.0))
  assert_eq(l[1].bottom_m, Some(55.0))
}

///|
test "QC breaks and wide intervals leave unknown thickness" {
  let c = hypoxia([
    None,
    point(0, 3),
    point(1, 1),
    None,
    None,
    point(3, 1),
    point(4, 3),
    point(11, 0),
    None,
  ]).unwrap()
  assert_eq(c.length(), 3)
  assert_eq(c[0].layers[0].top_m, Some(5.0))
  assert_eq(c[0].layers[0].bottom_m, None)
  assert_eq(c[1].layers[0].top_m, None)
  assert_eq(c[1].layers[0].bottom_m, Some(35.0))
  assert_eq(c[2].layers[0].top_m, None)
  assert_eq(c[2].layers[0].bottom_m, None)
  for segment in c {
    assert_eq(segment.layers[0].thickness_m, None)
  }
}

///|
test "no coverage, no hypoxia and invalid inputs are distinct" {
  assert_true(hypoxia([None]).unwrap().is_empty())
  let c = hypoxia([point(1, 3), point(7, 2)], threshold_mg_l=1).unwrap()
  assert_eq(c.length(), 1)
  assert_eq(c[0].minimum.index, 7)
  assert_true(c[0].layers.is_empty())
  assert_true(hypoxia([point(1, 0), None, point(0, 1)]) is None)
  assert_true(hypoxia([point(0, 0), point(0, 1)]) is None)
  assert_true(hypoxia([point(0, -1)]) is None)
  assert_true(hypoxia([point(0, 0.0 / 0.0)]) is None)
  assert_true(hypoxia([], max_gap_m=1.0 / 0.0) is None)
  assert_true(hypoxia([], threshold_mg_l=0) is None)
}
