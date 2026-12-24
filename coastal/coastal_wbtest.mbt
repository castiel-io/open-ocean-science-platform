///|
fn path(h : Double, k : Double) -> Array[Station] {
  [{ distance_m: 0, depth_m: h, }, { distance_m: 100000, depth_m: k, }]
}

///|
test "constant depth, direction symmetry, split slopes" {
  let flat = tsunami_travel(path(4000, 4000)).unwrap()
  assert_eq(flat[0].elapsed_s, 0)
  assert_true(
    (flat[1].elapsed_s - 100000.0 / (9.80665 * 4000).sqrt()).abs() < 1.0e-10,
  )
  let ab = tsunami_travel(path(4000, 40)).unwrap()
  let ba = tsunami_travel(path(40, 4000)).unwrap()
  let span = path(4000, 40)
  let mid : Station = { distance_m: 50000, depth_m: 2020, }
  let split = tsunami_travel([span[0], mid, span[1]]).unwrap()
  assert_eq(ab[1].elapsed_s, ba[1].elapsed_s)
  assert_true((split[2].elapsed_s - ab[1].elapsed_s).abs() < 1.0e-10)
  assert_true(ab[1].elapsed_s > flat[1].elapsed_s)
}

///|
test "pressure offset and wind direction on shelf" {
  let shelf = path(50, 50)
  let low = surge_setup(shelf, 980, 1010, 0, 0.002).unwrap()
  assert_true((low.total_m - 3000.0 / (1025.0 * 9.80665)).abs() < 1.0e-12)
  let a = surge_setup(shelf, 1010, 1010, 20, 0.002).unwrap()
  let b = surge_setup(shelf, 1010, 1010, -20, 0.002).unwrap()
  assert_eq(a.wind_m, -b.wind_m)
  assert_true(
    (a.wind_m - 1.225 * 0.002 * 400 * 100000.0 / (1025.0 * 9.80665 * 50)).abs() <
    1.0e-12,
  )
  let slight = surge_setup(path(50, 50.00000000001), 1010, 1010, 20, 0.002).unwrap()
  assert_true((a.wind_m - slight.wind_m).abs() < 1.0e-12)
}

///|
test "no dry path, reversed distance or large linearization" {
  let bad = path(5, 6)
  bad[1] = bad[0]
  for line in [[], bad, path(10, 0), path(10, 0.0 / 0.0)] {
    assert_true(tsunami_travel(line) is None)
    assert_true(surge_setup(line, 1000, 1013, 0, 0.002) is None)
  }
  assert_true(surge_setup(path(3, 1), 960, 1013, 50, 0.003) is None)
  assert_true(surge_setup(path(80, 80), 1000, 1013, 81, 0.003) is None)
  assert_true(surge_setup(path(80, 80), 1000, 1013, 20, -0.003) is None)
}
