///|
test "crossing the date line, full longitude and a single meridian" {
  let b = box("170,-10,-170,10")
  for x in [-180.0, -170.0, 170.0, 180.0] {
    assert_true(b.contains(x, 10))
  }
  assert_false(b.contains(0, 0))
  assert_false(b.contains(175, -11))
  assert_true(box("-180,-90,180,90").contains(0, 90))
  let edge = box("180,-20,180,20")
  assert_true(edge.contains(-180, 0))
  assert_false(edge.contains(179, 0))
}

///|
test "bad geographic extents and missing positions" {
  for raw in ["0,1,1,0", "0,0,181,1", "0,0", "a,b,c,d"] {
    let rejected = try {
      ignore(box(raw))
      false
    } catch {
      _ => true
    }
    assert_true(rejected)
  }
  assert_false(box("-180,-90,180,90").contains(0.0 / 0.0, 0))
}

///|
fn point(index : Int32, depth_m : Double, value : Double) -> Level {
  { index, depth_m, value, }
}

///|
test "choose a signed slope, skipping a missing level and a wide interval" {
  let ps = [
    point(0, 0, 10),
    point(1, 10, 8),
    point(3, 11, 40),
    point(4, 112, 0),
    point(5, 122, 2),
  ]
  guard steepest(ps) is Some(g) else { fail("missing maximum") }
  assert_eq(g.from_m, 0.0)
  assert_eq(g.per_m, -0.2)
}

///|
test "no interface for constant or invalid profiles" {
  assert_true(steepest([point(0, 0, 2), point(1, 3, 2)]) is None)
  assert_true(steepest([point(0, 0, 2), point(1, 0, 3)]) is None)
  assert_true(steepest([point(0, 0, 2), point(1, 3, 99999)]) is None)
}
