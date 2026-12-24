///|
test "uniform channel recovers the unfolded path for both launch directions" {
  let a = 5.0 * @math.PI / 180
  for degrees in [-5.0, 5.0] {
    for water in [150.0, 200.0] {
      let path = trace_channel(straight(), 1, degrees, water, 90000, 7).unwrap()
      assert_true(path.stop is EventLimit && path.events.length() == 7)
      for i, e in path.events {
        let dz = i.to_double() * water +
          (if degrees > 0 { water - 100 } else { 100.0 })
        let bottom = (i % 2 == 0) == (degrees > 0)
        assert_true((e.kind is BottomBounce) == bottom)
        assert_true((e.kind is SurfaceBounce) != bottom)
        assert_true(e.point.depth_m == (if bottom { water } else { 0.0 }))
        assert_true((e.point.range_m - dz / @math.tan(a)).abs() < 1.0e-8)
        assert_true(
          (e.point.time_s - dz / (1500 * @math.sin(a))).abs() < 1.0e-10,
        )
        assert_true(
          (e.incident_deg - (if bottom { 5.0 } else { -5.0 })).abs() < 1.0e-10,
        )
        assert_true(e.outgoing_deg == -e.incident_deg)
      }
      let at_event = trace_channel(
        straight(),
        1,
        degrees,
        water,
        path.endpoint.range_m,
        8,
      ).unwrap()
      assert_true(
        at_event.stop is RangeReached && at_event.events.length() == 7,
      )
    }
  }
}

///|
test "clip on the returning leg of a reflection inside a layer" {
  let a = 5.0 * @math.PI / 180
  let path = trace_channel(straight(), 1, 5, 150, 800, 10).unwrap()
  assert_true(path.stop is RangeReached && path.events.length() == 1)
  assert_true(
    (path.endpoint.depth_m - (200 - 800 * @math.tan(a))).abs() < 1.0e-10,
  )
  assert_true(
    (path.endpoint.time_s - 800 / (1500 * @math.cos(a))).abs() < 1.0e-12,
  )
}

///|
test "alternating refraction and reflection agree with single branch solvers" {
  let cast = [
    ray_point(2, 0, 1510),
    ray_point(3, 60, 1500),
    ray_point(4, 140, 1504),
  ]
  let path = trace_channel(cast, 3, 3, 80, 50000, 3).unwrap()
  let free = rays(cast, 3).unwrap()
  let hit = trace_bottom(cast, 3, [bed_point(0, 80), bed_point(3000, 80)]).unwrap().lower
  guard path.events is [a, b, c] else { fail("expected three events") }
  assert_true(
    a.kind is BottomBounce && b.kind is RefractTurn && c.kind is BottomBounce,
  )
  assert_true((a.point.range_m - hit.endpoint.range_m).abs() < 1.0e-8)
  assert_true((a.incident_deg - hit.incident_deg.unwrap()).abs() < 1.0e-10)
  assert_true(b.point.depth_m == free.upper.endpoint.depth_m)
  assert_true(b.incident_deg == 0 && b.outgoing_deg == 0)
  let upper = free.upper.endpoint
  assert_true(
    (b.point.range_m - (2 * hit.endpoint.range_m + upper.range_m)).abs() <
    1.0e-8,
  )
  assert_true(
    (c.point.time_s - (3 * hit.endpoint.time_s + 2 * upper.time_s)).abs() <
    1.0e-10,
  )
}

///|
test "never invent a surface, fill a gap or decide an exact critical contact" {
  let water = [
    ray_point(40, 5, 1500),
    ray_point(41, 80, 1500),
    ray_point(42, 150, 1500),
  ]
  let edge = trace_channel(water, 41, 5, 140, 10000, 5).unwrap()
  assert_true(
    edge.stop is ProfileEdge &&
    edge.endpoint.depth_m == 5 &&
    edge.events.length() == 1,
  )
  let c = 1500.0 / @math.cos(5.0 * (@math.PI / 180))
  let contact = trace_channel(
    [water[1], ray_point(42, 150, c)],
    41,
    5,
    150,
    10000,
    1,
  ).unwrap()
  assert_true(contact.stop is CriticalContact && contact.events.is_empty())
  for next in [ray_point(43, 150, 1500), ray_point(42, 181, 1500)] {
    let gap = trace_channel([water[1], next], 41, 5, 100, 10000, 1).unwrap()
    assert_true(gap.stop is ProfileGap && gap.endpoint.time_s == 0)
  }
}

///|
test "reject invalid launch, profile, range, bottom and event budget" {
  let s = straight()
  assert_true(trace_channel(s, 0, 3, 200, 200, 2) is None)
  assert_true(trace_channel(s, 3, 3, 200, 200, 2) is None)
  assert_true(trace_channel(s, 1, 0, 200, 200, 2) is None)
  assert_true(trace_channel(s, 1, -11, 200, 200, 2) is None)
  assert_true(trace_channel(s, 1, 3, 100, 200, 2) is None)
  assert_true(trace_channel(s, 1, 3, 200, 100001, 2) is None)
  assert_true(trace_channel(s, 1, 3, 200, 200, 0) is None)
  assert_true(trace_channel(s, 1, 3, 200, 200, 65) is None)
  assert_true(trace_channel([s[1], s[1]], 1, 3, 200, 200, 2) is None)
}
