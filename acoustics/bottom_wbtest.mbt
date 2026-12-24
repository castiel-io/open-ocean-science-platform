///|
fn bed_point(x : Double, z : Double) -> BottomPoint {
  { range_m: x, depth_m: Some(z), }
}

///|
fn straight() -> Array[Sample] {
  [ray_point(0, 0, 1500), ray_point(1, 100, 1500), ray_point(2, 200, 1500)]
}

///|
test "uniform layer hits a horizontal seabed after a profile and a bed knot" {
  let bed = [bed_point(0, 125), bed_point(200, 125), bed_point(1000, 125)]
  let r = trace_bottom(straight(), 10, bed).unwrap()
  let a = @math.PI / 18
  assert_true(r.upper.stop is FreeEnd(Edge))
  let p = r.lower
  assert_true(p.stop is Reflection && p.segment == Some(1))
  assert_true((p.endpoint.range_m - 125.0 / @math.tan(a)).abs() < 1.0e-9)
  assert_true(
    (p.endpoint.time_s - 125.0 / (1500.0 * @math.sin(a))).abs() < 1.0e-12,
  )
  assert_true((p.incident_deg.unwrap() - 10).abs() < 1.0e-11)
  assert_true((p.reflected_deg.unwrap() + 10).abs() < 1.0e-11)
}

///|
test "a rising slope may send the reflected ray backwards" {
  let p = trace_bottom(straight(), 10, [bed_point(0, 220), bed_point(200, 20)]).unwrap().lower
  assert_true(p.stop is Reflection)
  assert_true(
    (p.endpoint.range_m - 220.0 / (1 + @math.tan(@math.PI / 18))).abs() < 1.0e-9,
  )
  assert_true((p.reflected_deg.unwrap() + 100).abs() < 1.0e-10)
}

///|
test "linear sound gradient has a circular first crossing and an analytic time" {
  let samples = [
    ray_point(0, 0, 1510),
    ray_point(1, 100, 1500),
    ray_point(2, 200, 1510),
  ]
  let r = trace_bottom(samples, 3, [bed_point(0, 110), bed_point(1500, 110)]).unwrap()
  let a = 3.0 * @math.PI / 180
  let critical = 1500.0 / @math.cos(a)
  let b = @math.acos(1501.0 / critical)
  let p = r.lower
  assert_true(p.stop is Reflection && r.upper.stop is FreeEnd(Turn))
  assert_true(
    (p.endpoint.range_m - critical * (@math.sin(a) - @math.sin(b)) / 0.1).abs() <
    1.0e-8,
  )
  assert_true(
    (p.endpoint.time_s -
    (@math.atanh(@math.sin(a)) - @math.atanh(@math.sin(b))) / 0.1).abs() <
    1.0e-10,
  )
  assert_true((p.reflected_deg.unwrap() + b * 180 / @math.PI).abs() < 1.0e-9)
  let early = trace_bottom(samples, 3, [bed_point(0, 130), bed_point(100, 102)]).unwrap()
  assert_true(early.upper.stop is Uncovered)
  let uphill = trace_bottom(samples, 3, [bed_point(0, 130), bed_point(100, 80)]).unwrap().upper
  assert_true(uphill.stop is Reflection && uphill.incident_deg.unwrap() < 0)
}

///|
test "both ends clear, but a tangent or two close roots occur inside a layer" {
  let samples = [ray_point(0, 0, 1500), ray_point(1, 100, 1510)]
  let a = @math.PI / 60
  let b = a / 2
  let c = 1500.0 / @math.cos(a)
  let x = c * (@math.sin(a) - @math.sin(b)) / 0.1
  let z = (c * @math.cos(b) - 1500) / 0.1
  let slope = @math.tan(b)
  fn line(d : Double) -> BottomPath {
    let q = z - d - slope * x
    trace_bottom(samples, 3, [bed_point(0, q), bed_point(900, q + 900 * slope)]).unwrap().lower
  }
  let tangent = line(0)
  assert_true(tangent.stop is Grazing && tangent.reflected_deg is None)
  assert_true((tangent.endpoint.range_m - x).abs() < 1.0e-8)
  let first = line(0.1)
  assert_true(first.stop is Reflection && first.endpoint.range_m < x)
  assert_true(line(-0.1).stop is FreeEnd(Turn))
}

///|
test "first contact on a discontinuous bottom slope is a corner" {
  let z = 400.0 * @math.tan(@math.PI / 18)
  let p = trace_bottom(straight(), 10, [
      bed_point(0, z),
      bed_point(400, z),
      bed_point(900, 200),
    ]).unwrap().lower
  assert_true(p.stop is Corner && p.reflected_deg is None)
  assert_eq(p.endpoint.range_m, 400)
}

///|
test "gaps on either axis preserve the last supported position" {
  let z = bed_point(0, 300)
  let missing : BottomPoint = { range_m: 300, depth_m: None, }
  let r = trace_bottom(straight(), 10, [
      z,
      bed_point(100, 300),
      missing,
      bed_point(400, 10),
    ]).unwrap().lower
  assert_true(r.stop is Uncovered && r.segment is None)
  assert_eq(r.endpoint.range_m, 100)
  assert_true(
    (r.endpoint.depth_m - 100.0 * @math.tan(@math.PI / 18)).abs() < 1.0e-10,
  )
  for
    points in [
      [z, bed_point(5001, 1)],
      [bed_point(1, 300), bed_point(1000, 1)],
      [{ ..z, depth_m: None, }, bed_point(1000, 1)],
    ] {
    let end = trace_bottom(straight(), 10, points).unwrap().lower
    assert_true(end.stop is Uncovered && end.endpoint.range_m == 0)
  }
  let cast = [
    ray_point(0, 0, 1500),
    ray_point(1, 50, 1500),
    ray_point(3, 100, 1500),
  ]
  let p = trace_bottom(cast, 10, [z, bed_point(5000, 30)]).unwrap().lower
  assert_true(p.stop is FreeEnd(Gap) && p.endpoint.depth_m == 50)
}

///|
test "invalid geometry and a source on the bottom have no solution" {
  let a = bed_point(0, 100)
  let b = bed_point(500, 100)
  let nan = 0.0 / 0.0
  for
    bed in [
      [],
      [a],
      [a, a],
      [b, a],
      [a, bed_point(1, 0)],
      [a, bed_point(1, 12001)],
      [a, bed_point(100001, 5)],
      [a, bed_point(0.0001, 90)],
      [a, bed_point(nan, 100)],
      [a, bed_point(1, nan)],
    ] {
    assert_true(trace_bottom(straight(), 10, bed) is None)
  }
  assert_true(trace_bottom([ray_point(0, 100, 1500)], 3, [a, b]) is None)
  assert_true(trace_bottom(straight(), nan, [a, b]) is None)
}

///|
test "decimal millimetre spacing survives rounding of absolute ranges" {
  for (x, y) in [(1.0, 1.001), (90000.006, 90000.007)] {
    let a = bed_point(x, 100)
    let b = bed_point(y, 100)
    assert_true(trace_bottom(straight(), 5, [a, b]) is Some(_))
    assert_true(
      trace_bottom(straight(), 5, [a, bed_point(y - 1.0e-7, 100)]) is None,
    )
  }
  assert_true(
    facet([bed_point(0.07, 100), bed_point(5000.07, 100)], 0) is Some(_),
  )
  assert_true(
    facet([bed_point(0.07, 100), bed_point(5000.070001, 100)], 0) is None,
  )
}
