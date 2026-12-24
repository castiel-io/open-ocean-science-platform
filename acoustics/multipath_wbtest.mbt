///|
test "millimetre boundary survives decimal rounding" {
  assert_true(interior(1.0, 1.001))
  assert_false(interior(1.000001, 1.001))
  assert_false(interior(0.000999, 1.001))
}

///|
fn channel_fixture() -> FlatChannel {
  {
    water_m: 100,
    source_m: 50,
    range_m: 100,
    speed_m_s: 1500,
    min_deg: -90,
    max_deg: 90,
    reflections: 3,
    absorption_db_km: 2,
    surface_db: 1.25,
    bottom_db: 4.5,
  }
}

///|
test "direct and equal-time reflected paths retain distinct contacts and losses" {
  let c = channel_fixture()
  let r = multipath(c, [50]).unwrap()[0]
  assert_true(r.coverage is InFan && r.higher_orders_possible)
  assert_eq(r.arrivals.map(a => a.image), [0, -1, 1, -2, 2, -3, 3])
  let direct = r.arrivals[0]
  assert_eq((direct.launch_deg, direct.arrival_deg), (0.0, 0.0))
  assert_eq(direct.contacts.length(), 0)
  assert_true((direct.loss_db - 40.2).abs() < 1.0e-10)
  assert_eq(r.best_loss_db, Some(direct.loss_db))
  let up = r.arrivals[1]
  let down = r.arrivals[2]
  assert_eq(up.time_s, down.time_s)
  assert_true((up.launch_deg + 45).abs() < 1.0e-11)
  assert_eq(up.arrival_deg, -up.launch_deg)
  assert_eq(up.contacts[0].range_m, 50.0)
  assert_eq(up.contacts[0].depth_m, 0.0)
  assert_eq(down.contacts[0].depth_m, 100.0)
  assert_true((down.loss_db - up.loss_db - 3.25).abs() < 1.0e-10)
  let third = r.arrivals[6]
  assert_eq(third.contacts.map(v => v.depth_m), [100.0, 0.0, 100.0])
  assert_true((third.length_m - 316.22776601683796).abs() < 1.0e-10)
  assert_eq((third.surface_hits, third.bottom_hits), (1, 2))
  assert_true((third.spreading_db - 50.0).abs() < 1.0e-10)
  assert_true((third.absorption_db - 0.6324555320336759).abs() < 1.0e-10)
  assert_eq(third.reflection_db, 10.25)
  assert_true(
    (r.spread_s.unwrap() - (third.time_s - direct.time_s)).abs() < 1.0e-14,
  )
}

///|
test "directional coverage separates missing paths, loss and a reflection cap" {
  let c = {
    ..channel_fixture(),
    source_m: 30,
    min_deg: -10,
    max_deg: 10,
    absorption_db_km: 0,
  }
  let rows = multipath(c, [5, 20, 30, 46, 80], limit_db=Some(40.05)).unwrap()
  assert_true(rows[0].coverage is OutsideFan && rows[4].coverage is OutsideFan)
  assert_true(rows[0].spread_s is None && rows[0].best_loss_db is None)
  assert_true(rows[1].coverage is InFan && rows[2].coverage is InFan)
  assert_true(rows[3].coverage is AboveLimit)
  assert_eq(rows[3].arrivals.length(), 1)
  assert_eq(rows[3].spread_s, Some(0.0))
  assert_true(!rows[3].higher_orders_possible)
  let narrow = { ..channel_fixture(), min_deg: -45, max_deg: -45, }
  let up = multipath(narrow, [50]).unwrap()[0]
  assert_eq(up.arrivals.map(a => a.image), [-1])
  assert_true(up.coverage is InFan && !up.higher_orders_possible)
  let capped = multipath({ ..narrow, reflections: 0, }, [50]).unwrap()[0]
  assert_true(capped.coverage is OrderLimit && capped.higher_orders_possible)
  let low = multipath(channel_fixture(), [50], limit_db=Some(0)).unwrap()[0]
  assert_true(low.coverage is OrderLimit)
  let exact = multipath(c, [30], limit_db=Some(40)).unwrap()[0]
  assert_true(exact.coverage is InFan)
}

///|
test "summing actual segments recovers total time, distance and alternating launch angles" {
  let c = {
    ..channel_fixture(),
    source_m: 17.5,
    range_m: 1725,
    reflections: 16,
  }
  for r in multipath(c, [0.001, 13, 77, 99.999]).unwrap() {
    assert_eq(r.arrivals.length(), 33)
    let mut previous = 0.0
    for path in r.arrivals {
      assert_true(path.time_s >= previous)
      previous = path.time_s
      let mut x = 0.0
      let mut z = c.source_m
      let mut time = 0.0
      let mut angle = path.launch_deg
      let endpoints = path.contacts.copy()
      endpoints.push({
        range_m: c.range_m,
        depth_m: r.depth_m,
        time_s: path.time_s,
      })
      for i, v in endpoints {
        assert_true(v.range_m > x)
        let dx = v.range_m - x
        let dz = v.depth_m - z
        assert_true(
          (dz - dx * @math.tan(angle * @math.PI / 180.0)).abs() < 1.0e-9,
        )
        time += @math.hypot(dx, dz) / c.speed_m_s
        assert_true((time - v.time_s).abs() < 1.0e-12)
        if i < path.contacts.length() {
          angle = -angle
        }
        x = v.range_m
        z = v.depth_m
      }
      assert_eq(angle, path.arrival_deg)
      assert_true((time * c.speed_m_s - path.length_m).abs() < 1.0e-9)
    }
  }
}

///|
test "reject non-finite or unbounded requests before emitting a partial line of receivers" {
  let c = channel_fixture()
  let nan = 0.0 / 0.0
  let inf = 1.0 / 0.0
  for
    bad in [
      { ..c, range_m: 0.99, },
      { ..c, source_m: 0, },
      { ..c, source_m: 100, },
      { ..c, range_m: inf, },
      { ..c, water_m: 12001, },
      { ..c, speed_m_s: nan, },
      { ..c, reflections: 17, },
      { ..c, reflections: -1, },
      { ..c, min_deg: 91, },
      { ..c, min_deg: 5, max_deg: 4, },
      { ..c, absorption_db_km: -1, },
      { ..c, surface_db: nan, },
      { ..c, bottom_db: 121, },
    ] {
    assert_true(multipath(bad, [50]) is None)
  }
  for
    depths in [
      [],
      [0.0],
      [100],
      [30, 30],
      [10, 5],
      [10, nan],
      Array::makei(65, i => i.to_double() + 1),
    ] {
    assert_true(multipath(c, depths) is None)
  }
  for limit in [inf, nan, -1.0, 1000001.0] {
    assert_true(multipath(c, [50], limit_db=Some(limit)) is None)
  }
}
