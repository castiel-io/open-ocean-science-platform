///|
/// A synthetic two-layer ocean with a diagonal-free horizontal divide.
/// The two regional polygons here do not describe real geography.
fn fixture() -> Atlas {
  {
    pressure: [0.0, 100.0],
    levels: Array::make(4095, 2),
    ratios: Array::make(184275, 9.0e90),
    divide: {
      axis: [100, 104, 108, 112, 116, 120],
      values: [15, 8, 8, 8, 8, 5],
    },
    west: { axis: [10, 20, 30], values: [10, 10, 10], },
    east: { axis: [10, 30], values: [20, 20], },
  }
}

///|
test "explicit anomaly, missing inputs and brackish regional relation" {
  assert_eq(absolute(35, 0), Some(35.16504))
  assert_true((absolute(35, 0.001).unwrap() - 35.20020504).abs() < 1.0e-12)
  let a = fixture()
  assert_eq(a.salinity(0, 5, 15, 20), Some(0.087))
  assert_eq(a.salinity(0, 5, -345, 20), Some(0.087))
  assert_true(a.salinity(0, 5, 10, 20) is None)
  assert_true(a.salinity(0, 5, 20, 20) is None)
  for bad in [-1.0, 1.0 / 0.0, 0.0 / 0.0] {
    assert_true(absolute(bad, 0) is None)
    assert_true(absolute(35, bad) is None)
    assert_true(a.salinity(33, bad, 15, 20) is None)
  }
  assert_true(a.salinity(35, 0, 15, -87) is None)
  assert_true(a.salinity(35, 0, 15, 90) is None)
}

///|
test "bilinear weights, pressure interpolation, wrapping and bottom clamp" {
  let a = fixture()
  for i in 0..<2 {
    for j in 0..<2 {
      let offset = (45 * i + j) * 45
      let v = (i + 2 * j).to_double() * 0.0001
      a.ratios[offset] = v
      a.ratios[offset + 1] = v + 0.0004
    }
  }
  let sp = 35.0
  for lon in [1.0, -359.0, 361.0] {
    let mid = a.salinity(sp, 25, lon, -84).unwrap()
    assert_true((mid - absolute(sp, 0.000225).unwrap()).abs() < 1.0e-11)
    assert_eq(a.salinity(sp, 100, lon, -84), a.salinity(sp, 5000, lon, -84))
  }
  assert_true(a.salinity(sp, 0, 1081, 0) is None)
}

///|
test "a dry plane is missing, partial cells use the mean of wet corners" {
  let a = fixture()
  assert_true(a.salinity(35, 0, 0, -86) is None)
  a.ratios[45] = 0.0004
  a.ratios[2025] = 0.0002
  assert_eq(a.salinity(35, 0, 0, -86), absolute(35, 0.0003))
  assert_true(a.salinity(35, 10, 0, -86) is None)
  assert_true(a.salinity(35, 0, 360, -86) is Some(_))
}

///|
test "only a corner on the same side of a divide contributes" {
  let a = fixture()
  // Cell 108..112 E, 6..10 N, with the synthetic divide at 8 N.
  let start = (27 * 45 + 23) * 45
  a.ratios[start] = 0.0002
  a.ratios[start + 45] = 0.0008
  assert_eq(a.salinity(35, 0, 110, 7), absolute(35, 0.0002))
  assert_eq(a.salinity(35, 0, 110, 9), absolute(35, 0.0008))
}

///|
test "numeric vectors require exact sizes and finite numbers" {
  let ok = vector("x[2] = { 3, 5 }", "x", 2)
  assert_eq(ok, [3.0, 5.0])
  for
    text in [
      "", "x[2]={3}", "x[2]={3,4,5}", "x[2]={0,NaN}", "x[2]={3,4", "x[2]={3,foo()}",
    ] {
    let bad = try {
      ignore(vector(text, "x", 2))
      false
    } catch {
      _ => true
    }
    assert_true(bad)
  }
  let rejected = try {
    ignore(Atlas::read("3.06.16", ""))
    false
  } catch {
    _ => true
  }
  assert_true(rejected)
}
