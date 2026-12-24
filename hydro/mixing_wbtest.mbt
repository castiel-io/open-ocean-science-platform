///|
test "water mass fractions reconstruct tracers and retain the order of the chosen endmembers" {
  let tri = endmembers("33,0,37,0,33,12")
  assert_eq(tri.fractions(33, 0), Some([1.0, 0, 0]))
  assert_eq(tri.fractions(35, 6), Some([0.0, 0.5, 0.5]))
  assert_eq(tri.fractions(34, 3), Some([0.5, 0.25, 0.25]))
  let reverse = endmembers("33,12,37,0,33,0")
  assert_eq(reverse.fractions(34, 3), Some([0.25, 0.25, 0.5]))
  assert_true(tri.fractions(36, 6) is None && tri.fractions(32.999, 0) is None)
  assert_true(tri.fractions(0.0 / 0.0, 0) is None)
}

///|
test "no inference from collinear, ill-conditioned or unphysical water types" {
  for
    raw in [
      "33,10,30", "33,0,33,0,35,10", "33,2,34,4,35,6", "33,2,34,4,35,6.000000001",
      "43,0,35,0,35,20", "35,NaN,32,1,34,4", "35,2,32,1,34,-5",
    ] {
    assert_true((Some(endmembers(raw)) catch { _ => None }) is None)
  }
}

///|
test "membership reports retain the original sampled levels only" {
  let p = mock_profile("12345", 0, 35)
  let report = mixing_row(
    p,
    Some(site_cast(p, gap=true)),
    endmembers("35,15,35,12,36,9"),
  )
  guard report
    is {
      "eligible": Number(2, ..),
      "outside": Number(2, ..),
      "levels": Array(rows),
      ..
    } else {
    fail("profile")
  }
  assert_true(
    rows[0] is { "status": String("vertex"), "dominant": Number(0, ..), .. },
  )
  assert_true(
    rows[1] is { "status": String("edge"), "dominant": Number(1, ..), .. },
  )
  assert_true(
    rows[3]
    is {
      "level": Number(4, ..),
      "status": String("outside"),
      "dominant": Null,
      "fractions": Null,
      ..
    },
  )
  let tie = mixing_row(p, Some(site_cast(p)), endmembers("34,15,36,15,35,0"))
  assert_true(
    tie
    is {
      "levels": Array([{ "dominant": Null, "status": String("edge"), .. }, ..]),
      ..
    },
  )
}
