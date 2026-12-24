///|
fn near_value(a : Double, b : Double, tolerance : Double) -> Unit raise {
  assert_true((a - b).abs() <= tolerance)
}

///|
test "right handed axes, inward depth and polar longitude convention" {
  let x = project(0, 0, 10).unwrap()
  assert_eq((x.x_m, x.y_m, x.z_m), (6370990.0, 0.0, 0.0))
  let y = project(90, 0, 0).unwrap()
  assert_eq((y.x_m, y.y_m, y.z_m), (0.0, 6371000.0, 0.0))
  for (lat, z) in [(90.0, 6370000.0), (-90.0, -6370000.0)] {
    let pole = project(135, lat, 1000).unwrap()
    assert_eq((pole.lon, pole.x_m, pole.y_m, pole.z_m), (0.0, 0.0, 0.0, z))
    assert_eq(inverse(0, 0, z).unwrap().lon, 0.0)
  }
  assert_eq(project(180, 0, 0).unwrap().lon, -180.0)
  assert_eq(inverse(-6371000, 0, 0).unwrap().lon, -180.0)
}

///|
test "round trip across the ocean shell including near-polar samples" {
  for lon in [-180.0, -179.999, -121.5, -90.0, -0.01, 0.0, 90.0, 172.2, 180.0] {
    for lat in [-90.0, -89.999999, -44.75, 0.0, 28.7, 89.999999, 90.0] {
      for depth in [0.0, 0.003, 842.317, 12000.0] {
        let p = project(lon, lat, depth).unwrap()
        let q = inverse(p.x_m, p.y_m, p.z_m).unwrap()
        near_value(q.lon, p.lon, 1.0e-11)
        near_value(q.lat, p.lat, 1.0e-11)
        near_value(q.depth_m, depth, 1.0e-8)
      }
    }
  }
}

///|
test "great circles wrap and bearings are measured clockwise from north" {
  let arc = RADIUS_M * RAD
  let east = destination(179, 0, 90, 3 * arc).unwrap()
  near_value(east.lon, -178, 1.0e-11)
  near_value(east.lat, 0, 1.0e-11)
  let west = destination(-179, 0, 270, 3 * arc).unwrap()
  near_value(west.lon, 178, 1.0e-11)
  let over = destination(32, 88, 360, 4 * arc).unwrap()
  near_value(over.lat, 88, 1.0e-11)
  near_value(over.lon, -148, 1.0e-11)
  let at_pole = destination(30, 80, 0, 10 * arc).unwrap()
  assert_eq((at_pole.lon, at_pole.lat), (0.0, 90.0))
  let from_north = destination(40, 90, 180, 2 * arc).unwrap()
  near_value(from_north.lon, 40, 1.0e-11)
  near_value(from_north.lat, 88, 1.0e-11)
  let from_south = destination(40, -90, 90, 2 * arc).unwrap()
  near_value(from_south.lon, 130, 1.0e-11)
  near_value(from_south.lat, -88, 1.0e-11)
  let half = @math.PI * RADIUS_M
  let opposite = destination(50, 26, 29, half).unwrap()
  near_value(opposite.lon, -130, 1.0e-11)
  near_value(opposite.lat, -26, 1.0e-11)
  for range_m in [0.0, 2 * half] {
    let start = destination(50, 26, 29, range_m).unwrap()
    assert_eq((start.lon, start.lat), (50.0, 26.0))
  }
}

///|
test "arc length agrees with spherical profile distance up to the antipode" {
  for
    (x, y) in [(179.9, 12.5), (-168, 87.5), (0, -90), (180, 90), (12.4, -48.3)] {
    let origin : @profiles.Near = { lon: x, lat: y, radius_km: 0, }
    for bearing in [0.0, 45.0, 90.0, 132.3, 180.0, 270.0, 360.0] {
      for range_m in [0.001, 7500.0, 1512345.6, @math.PI * RADIUS_M - 0.001] {
        let end = destination(x, y, bearing, range_m).unwrap()
        let distance = origin.distance_km(end.lon, end.lat).unwrap() * 1000
        near_value(distance, range_m, 5.0e-8)
      }
    }
  }
}

///|
test "profile preserves original indices and breaks at both kinds of gap" {
  let rows : Array[@seawater.Parcel] = []
  for
    (level, p_dbar) in [(2, 5.0), (3, 10.0), (5, 15.0), (6, 200.0), (7, 201.0)] {
    rows.push({ level, p_dbar, sa_g_kg: 35, ct_c: 15, })
  }
  let section = @seawater.Section::new(rows, 0).unwrap()
  let projected = profile(0, 0, section).unwrap()
  assert_eq(projected.map(v => v.level), [2, 3, 5, 6, 7])
  assert_eq(projected.map(v => v.connected_to_previous), [
    false, true, false, false, true,
  ])
  for i, v in projected {
    let depth = @seawater.depth_m(rows[i].p_dbar, 0).unwrap()
    assert_eq(v.point.depth_m, depth)
    near_value(v.point.x_m, RADIUS_M - depth, 1.0e-8)
  }
  assert_true(profile(0, 91, section) is None)
}

///|
fn sample_ray() -> @acoustics.RayPair {
  @acoustics.rays(
    [
      { level: 3, depth_m: 5, speed_m_s: 1500, },
      { level: 4, depth_m: 55, speed_m_s: 1491, },
      { level: 5, depth_m: 100, speed_m_s: 1490, },
      { level: 6, depth_m: 155, speed_m_s: 1491, },
      { level: 7, depth_m: 205, speed_m_s: 1500, },
    ],
    3,
  ).unwrap()
}

///|
test "independent branches start together and preserve time and range" {
  let pair = sample_ray()
  let path = rays(179.999, 0, 90, pair).unwrap()
  assert_eq(path.source_level, 5)
  assert_eq(path.critical_speed_m_s, pair.critical_speed_m_s)
  assert_true(path.upper.stop is Turn && path.lower.stop is Turn)
  assert_eq(path.cycle.unwrap().time_s, pair.cycle.unwrap().time_s)
  for (line, raw) in [(path.upper, pair.upper), (path.lower, pair.lower)] {
    assert_eq(line.vertices.length(), raw.vertices.length())
    assert_true(line.endpoint.point.lon < 0)
    for i, v in line.vertices {
      let original = raw.vertices[i]
      assert_eq(
        (v.range_m, v.time_s, v.point.depth_m),
        (original.range_m, original.time_s, original.depth_m),
      )
      let expected = 179.999 + original.range_m / (RADIUS_M * RAD)
      near_value(
        v.point.lon,
        if expected >= 180 {
          expected - 360
        } else {
          expected
        },
        1.0e-11,
      )
      near_value(
        @math.hypot(v.point.x_m, v.point.y_m),
        RADIUS_M - original.depth_m,
        1.0e-8,
      )
    }
  }
}

///|
test "unobserved continuation stays absent at a gap, an edge or a contact" {
  let pair = @acoustics.rays(
    [
      { level: 0, depth_m: 0, speed_m_s: 1510, },
      { level: 2, depth_m: 40, speed_m_s: 1500, },
      { level: 3, depth_m: 60, speed_m_s: 1500, },
    ],
    5,
  ).unwrap()
  let path = rays(110, -30, 128, pair).unwrap()
  assert_true(
    path.upper.stop is Gap && path.lower.stop is Edge && path.cycle is None,
  )
  assert_eq(path.upper.vertices.length(), 1)
  let contact = @acoustics.rays(
    [
      { level: 1, depth_m: 40, speed_m_s: 1500, },
      { level: 2, depth_m: 60, speed_m_s: pair.critical_speed_m_s, },
    ],
    5,
  ).unwrap()
  let touch = rays(0, 0, 0, contact).unwrap()
  assert_true(touch.lower.stop is Contact && touch.cycle is None)
}

///|
test "reject malformed branches and inconsistent two-turn metadata" {
  let pair = sample_ray()
  let a = pair.upper
  let source = a.vertices[0]
  let end = a.endpoint
  for
    corrupt in [
      { ..a, vertices: [], },
      { ..a, vertices: [source, source, end], },
      { ..a, vertices: [source, { ..end, depth_m: 101, }, end], },
      { ..a, vertices: [source, { ..end, time_s: 0, }, end], },
      { ..a, endpoint: { ..end, range_m: 0, }, },
      { ..a, endpoint: { ..end, time_s: 0.0 / 0.0, }, },
      { ..a, stop: Gap, },
    ] {
    assert_true(rays(0, 0, 0, { ..pair, upper: corrupt, }) is None)
  }
  assert_true(rays(0, 0, 0, { ..pair, cycle: None, }) is None)
  assert_true(
    rays(0, 0, 0, { ..pair, cycle: Some({ range_m: 10, time_s: 1, }), }) is None,
  )
  assert_true(rays(0, 0, 0, { ..pair, critical_speed_m_s: 1.0 / 0.0, }) is None)
}

///|
test "invalid positions, shell radii and non-finite inputs are rejected" {
  assert_true(project(181, 0, 0) is None && project(0, -91, 0) is None)
  assert_true(project(0, 0, -0.01) is None && project(0, 0, 12000.01) is None)
  assert_true(inverse(0, 0, 0) is None && inverse(6371001, 0, 0) is None)
  assert_true(inverse(0, 0, 6358999) is None)
  assert_true(
    destination(0, 0, -1, 1) is None && destination(0, 0, 361, 1) is None,
  )
  assert_true(
    destination(0, 0, 90, -1) is None &&
    destination(0, 0, 90, 2 * @math.PI * RADIUS_M + 1) is None,
  )
  for bad in [0.0 / 0.0, -1.0 / 0.0, 1.0 / 0.0] {
    assert_true(
      project(bad, 0, 0) is None &&
      project(0, bad, 0) is None &&
      project(0, 0, bad) is None,
    )
    assert_true(
      inverse(bad, 0, 0) is None &&
      inverse(0, bad, 0) is None &&
      inverse(0, 0, bad) is None,
    )
    assert_true(
      destination(0, 0, bad, 1) is None && destination(0, 0, 0, bad) is None,
    )
    assert_true(rays(0, 0, bad, sample_ray()) is None)
  }
}
