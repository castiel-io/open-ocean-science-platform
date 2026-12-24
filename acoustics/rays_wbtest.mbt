///|
fn ray_point(level : Int32, depth_m : Double, speed_m_s : Double) -> Sample {
  { level, depth_m, speed_m_s, }
}

///|
test "uniform water gives a straight ray and a tied minimum picks the shallowest sample" {
  let ps = [
    ray_point(12, 0, 1500),
    ray_point(13, 100, 1500),
    ray_point(14, 200, 1500),
  ]
  guard rays(ps, 10) is Some(r) else { fail("no ray") }
  assert_eq(r.source.level, 12)
  assert_true(r.upper.stop is Edge && r.lower.stop is Edge)
  assert_eq(r.upper.vertices.length(), 1)
  assert_eq(r.lower.vertices.length(), 3)
  let t = 10.0 * 3.141592653589793 / 180.0
  assert_true(
    (r.lower.endpoint.range_m - 200.0 * @math.cos(t) / @math.sin(t)).abs() <
    1.0e-9,
  )
  assert_true(
    (r.lower.endpoint.time_s - 200.0 / (1500.0 * @math.sin(t))).abs() < 1.0e-12,
  )
  assert_true(r.cycle is None)
}

///|
test "symmetric linear gradient turns and completes a full cycle" {
  let ps = [
    ray_point(0, 0, 1510),
    ray_point(1, 100, 1500),
    ray_point(2, 200, 1510),
  ]
  guard rays(ps, 3) is Some(r) else { fail("no ray") }
  guard r.cycle is Some(c) else { fail("no cycle") }
  assert_true(r.upper.stop is Turn && r.lower.stop is Turn)
  assert_true(
    (r.upper.endpoint.depth_m + r.lower.endpoint.depth_m - 200.0).abs() <
    1.0e-10,
  )
  assert_true(
    (r.lower.endpoint.range_m - r.upper.endpoint.range_m).abs() < 1.0e-10,
  )
  let t = 3.0 * 3.141592653589793 / 180.0
  let expected = 4.0 * 1500.0 * @math.sin(t) / (@math.cos(t) * 0.1)
  assert_true((c.range_m - expected).abs() < 1.0e-8)
  assert_true(
    (c.time_s - 4.0 * @math.atanh(@math.sin(t)) / 0.1).abs() < 1.0e-11,
  )
}

///|
test "a contact at the measured endpoint does not confirm a turn" {
  let limit = 1500.0 / @math.cos(3.0 * (3.141592653589793 / 180.0))
  let ps = [
    ray_point(0, 0, 1510),
    ray_point(1, 100, 1500),
    ray_point(2, 200, limit),
  ]
  guard rays(ps, 3) is Some(r) else { fail("no ray") }
  assert_true(r.lower.stop is Contact && r.upper.stop is Turn)
  assert_eq(r.lower.endpoint.depth_m, 200)
  assert_true(r.cycle is None)
}

///|
test "gaps stop both tracing directions before the discontinuity" {
  let ps = [
    ray_point(10, 0, 1510),
    ray_point(12, 50, 1500),
    ray_point(13, 151, 1510),
  ]
  guard rays(ps, 1) is Some(r) else { fail("no ray") }
  assert_true(r.lower.stop is Gap && r.upper.stop is Gap)
  assert_eq(r.upper.endpoint.range_m, 0.0)
  assert_eq(r.lower.endpoint.time_s, 0.0)
  assert_true(r.cycle is None)
}

///|
test "a single turning side does not close a cycle" {
  let ps = [
    ray_point(0, 0, 1520),
    ray_point(1, 100, 1500),
    ray_point(2, 200, 1501),
  ]
  guard rays(ps, 5) is Some(r) else { fail("no ray") }
  assert_true(r.upper.stop is Turn && r.lower.stop is Edge)
  assert_true(r.cycle is None)
  assert_eq(r.lower.endpoint.depth_m, 200.0)
}

///|
test "angle and profile domains" {
  let ps = [ray_point(0, 0, 1500), ray_point(1, 100, 1501)]
  assert_true(rays(ps, 0.1) is Some(_))
  assert_true(rays(ps, 10) is Some(_))
  for a in [0.0, 0.099, 10.1, 0.0 / 0.0, 1.0 / 0.0] {
    assert_true(rays(ps, a) is None)
  }
  assert_true(rays([], 5) is None)
  assert_true(rays([ps[0], ps[0]], 1) is None)
  assert_true(rays([ps[0], ray_point(1, 100, 0.0 / 0.0)], 1) is None)
}
