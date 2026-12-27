///|
test "shared pressures retain every observation, including the reference inside a layer" {
  let a = mock_profile("12345", 1, 35)
  let b = mock_profile("23456", 2, 35)
  let x = station(a, site_cast(a))
  let y = station(b, site_cast(b, cold=true))
  for reference in [0.0, 18.0, 80.0, 110.0, 160.0] {
    let grid = joint_grid(x, y, reference, [0, 17, 140, 160])
    for p in [0.0, 17.0, 40.0, 80.0, 120.0, 140.0, 160.0, reference] {
      assert_true(grid.contains(p))
    }
    for i, v in height_profile(x.knots, grid, reference) {
      assert_true(
        (v.unwrap() - height(x.knots, grid[i], reference).unwrap()).abs() <
        1.0e-12,
      )
    }
    let (_, forward, n, _) = leg_transport(x, y, reference, [0, 17, 140, 160])
    let (_, reverse, _, _) = leg_transport(y, x, reference, [0, 17, 140, 160])
    assert_eq(n, 3)
    assert_true(
      forward.unwrap() != 0 &&
      (forward.unwrap() + reverse.unwrap()).abs() < 1.0e-12,
    )
  }
}

///|
test "constant anomaly contrast gives a triangular velocity profile in pressure" {
  let a = mock_profile("12345", 10, 30)
  let b = mock_profile("23456", 11, 30)
  let p : Knot = { level: 0, p: 0, depth: 0, anomaly: 0, }
  let q : Knot = { level: 1, p: 80, depth: 79, anomaly: 0, }
  let x : Station = { sample: a, knots: [p, q], }
  let y : Station = {
    sample: b,
    knots: [{ ..p, anomaly: 1.0e-6, }, { ..q, anomaly: 1.0e-6, }],
  }
  let (layers, sv, _, f) = leg_transport(x, y, 80, [0, 80])
  let expected = 0.5 * 0.8 * @seawater.depth_m(80, 30).unwrap() / f * 1.0e-6
  assert_true((sv.unwrap() - expected).abs() < 1.0e-12)
  assert_true(layers[0] is { "bottom_left_relative_m_s": Number(0, ..), .. })
}

///|
test "invalid legs cannot make a complete transport section" {
  let a = mock_profile("12345", 1, 35)
  let b = mock_profile("23456", 2, 35)
  let c = mock_profile("34567", 3, 35)
  let casts = [
    Some(site_cast(a)),
    Some(site_cast(b, cold=true)),
    Some(site_cast(c, cold=true)),
  ]
  let out = transport_rows([a, b, c], casts, 3, 90, [10, 80, 120])
  guard out[0]
    is { "complete_legs": Number(2, ..), "left_relative_sv": Number(v, ..), .. } else {
    fail("two legs")
  }
  assert_true(v != 0)
  let delayed = transport_rows(
    [a, { ..b, juld: a.juld + 0.75, }, { ..c, juld: a.juld + 1.5, }],
    casts,
    3,
    90,
    [10, 120],
  )
  assert_true(
    delayed[0]
    is { "status": String("time_span"), "left_relative_sv": Null, .. },
  )
  let repeated = transport_rows([a, b, { ..c, wmo: a.wmo, }], casts, 3, 90, [
    10, 120,
  ])
  assert_true(
    repeated[0]
    is { "status": String("repeated_float"), "left_relative_sv": Null, .. },
  )
  let missing = transport_rows([a, b, c], [casts[0], None, casts[2]], 3, 90, [
    10, 120,
  ])
  assert_true(
    missing[0]
    is {
      "status": String("incomplete"),
      "complete_legs": Number(0, ..),
      "left_relative_sv": Null,
      ..
    },
  )
  let tropics = transport_rows(
    [{ ..a, lat: 1, }, { ..b, lat: 1, }],
    [casts[0], casts[1]],
    2,
    90,
    [10, 120],
  )
  assert_true(
    tropics[1] is { "status": String("latitude"), "left_relative_sv": Null, .. },
  )
}

///|
test "missing pressure segments disconnect farther layers, never poison valid ones" {
  let a = mock_profile("12345", 1, 35)
  let b = mock_profile("23456", 2, 35)
  let gap = { ..b, levels: b.levels.filter(l => l.index != 3), }
  let casts = [Some(site_cast(a)), Some(site_cast(gap, cold=true, gap=true))]
  let out = transport_rows([a, gap], casts, 2, 40, [0, 80, 160])
  assert_true(
    out[1]
    is {
      "status": String("coverage"),
      "eligible_layers": Number(1, ..),
      "left_relative_sv": Null,
      "layers": Array(
        [
          { "left_relative_sv": Number(_, ..), .. },
          { "left_relative_sv": Null, .. },
        ],
      ),
      ..
    },
  )
  let unsupported = transport_rows([a, gap], casts, 2, 100, [0, 80, 160])
  assert_true(unsupported[1] is { "eligible_layers": Number(0, ..), .. })
  for
    raw in ["700,10", "700,80,10", "700,0,10,10", "11000,10,700", "700,NaN,800"] {
    assert_true((Some(transport_grid(raw)) catch { _ => None }) is None)
  }
}
