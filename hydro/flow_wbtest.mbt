///|
fn mock_profile(id : String, x : Double, y : Double) -> @argo.Profile {
  let levels : Array[@argo.Level] = []
  for index, p_dbar in [0.0, 40.0, 80.0, 120.0, 160.0] {
    levels.push({
      index,
      p_dbar,
      t90_c: 10,
      sp: 35,
      p_error: 0,
      t_error: 0,
      sp_error: 0,
    })
  }
  {
    wmo: id,
    cycle: 1,
    index: 0,
    mode: "D",
    direction: "A",
    scheme: "Primary sampling",
    lat: y,
    lon: x,
    juld: 25000,
    position_qc: 1,
    time_qc: 1,
    slots: 5,
    status: "included",
    levels,
    rejected: [],
  }
}

///|
test "pressure integral uses signed pascals and clips linear anomalies" {
  let a : Knot = { level: 0, p: 10, depth: 9.94, anomaly: 1.0e-6, }
  let b : Knot = { level: 1, p: 60, depth: 59.6, anomaly: 3.0e-6, }
  let c : Knot = { level: 2, p: 110, depth: 109, anomaly: 3.0e-6, }
  let rows = [a, b, c]
  assert_true((height(rows, 35, 85).unwrap() - 1.375).abs() < 1.0e-12)
  assert_true((height(rows, 85, 35).unwrap() + 1.375).abs() < 1.0e-12)
  assert_eq(height(rows, 60, 60), Some(0.0))
  assert_true(height(rows, 9, 50) is None && height(rows, 110, 111) is None)
  let gap = [a, b, { ..c, level: 3, }]
  assert_true(height(gap, 10, 60) is Some(_) && height(gap, 10, 61) is None)
  assert_true(height(gap, 65, 65) is None)
  assert_true(height([a, { ..b, depth: 114, }], 20, 30) is None)
}

///|
fn synthetic_speed(a : Station, b : Station) -> Double raise {
  guard flow_rows(a, b, 90, [10])
    is [{ "left_relative_m_s": Number(v, ..), .. }] else {
    fail("missing flow")
  }
  v
}

///|
test "reversing stations or changing hemisphere reverses the leftward sign" {
  let left = mock_profile("12345", 179.5, 30)
  let right = mock_profile("67890", -179.5, 30)
  let origin : Knot = { level: 0, p: 0, depth: 0, anomaly: 0, }
  let end : Knot = { level: 1, p: 100, depth: 99, anomaly: 0, }
  let a : Station = { sample: left, knots: [origin, end], }
  let b : Station = {
    sample: right,
    knots: [{ ..origin, anomaly: 1.0e-6, }, { ..end, anomaly: 1.0e-6, }],
  }
  let v = synthetic_speed(a, b)
  assert_true(v > 0)
  assert_true((v + synthetic_speed(b, a)).abs() < 1.0e-13)
  let south = synthetic_speed({ ..a, sample: { ..left, lat: -30, }, }, {
    ..b,
    sample: { ..right, lat: -30, },
  })
  assert_true((v + south).abs() < 1.0e-13)
  let (distance, f) = geometry(left, right)
  assert_true(
    distance > 96 && distance < 97 && (f - 7.292115e-5).abs() < 1.0e-15,
  )
  assert_true((v * f * distance * 1000 - 0.8).abs() < 1.0e-12)
}

///|
test "flow rejects unsuitable sampling, estimated dates and ill-conditioned geometry" {
  let a = mock_profile("12345", 0, 35)
  let b = mock_profile("67890", 1, 35)
  let fit = cast_fixture(1, false, false)
  let knots = station(a, fit).knots
  assert_eq(knots.length(), 5)
  for
    p in [
      { ..a, lat: 0, },
      { ..a, lat: -4.9, },
      { ..a, lat: 90, },
      { ..a, time_qc: 8, },
      { ..a, position_qc: 8, },
      { ..a, index: 1, },
    ] {
    assert_true((Some(station(p, fit)) catch { _ => None }) is None)
  }
  for
    p in [
      { ..b, lon: 0, },
      { ..b, lon: 0.001, },
      { ..b, lon: 15, },
      { ..b, wmo: a.wmo, },
      { ..b, juld: 25001.01, },
      { ..b, lat: -35, },
    ] {
    assert_true((Some(geometry(a, p)) catch { _ => None }) is None)
  }
  ignore(geometry(a, { ..b, juld: 25001, }))
}

///|
test "target lists preserve pressure order but forbid duplicates and nonfinite levels" {
  let (reference, targets) = parse_pressures("100,80,10,100,150")
  assert_eq(reference, 100.0)
  assert_eq(targets, [80.0, 10.0, 100.0, 150.0])
  for text in ["100", "10,", "1,2,2", "-1,5", "1,10001", "NaN,1", "1,inf"] {
    assert_true((Some(parse_pressures(text)) catch { _ => None }) is None)
  }
}
