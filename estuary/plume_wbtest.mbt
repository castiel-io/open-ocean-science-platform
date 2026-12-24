///|
fn line(values : Array[Double?]) -> Array[Station] {
  Array::makei(values.length(), i => {
    km: 2.0 * i.to_double(),
    salinity: values[i],
  })
}

///|
fn reject(f : () -> Unit raise) -> Unit raise {
  let bad = try {
    f()
    false
  } catch {
    _ => true
  }
  assert_true(bad)
}

///|
test "both crossing directions interpolate and the gradient keeps its sign" {
  let p = line([Some(32), Some(12), Some(32), Some(22), Some(12)])
  let rows = transect(p, 2, 32, 0.5, 2, detail=true)
  assert_true(
    rows[0]
    is {
      "covered_km": Number(8, ..),
      "plume_km": Number(2, ..),
      "spans": [
        {
          "start_km": Number(1.5, ..),
          "end_km": Number(2.5, ..),
          "end_type": String("crossing"),
          ..
        },
        { "start_km": Number(7, ..), "end_type": String("edge"), .. },
      ],
      ..
    },
  )
  assert_true(rows[2] is { "gradient_per_km": Number(-10, ..), .. })
  assert_true(
    rows[3]
    is {
      "gradient_per_km": Number(10, ..),
      "fresh_fraction": Number(0, ..),
      ..
    },
  )
  assert_eq(transect(p, 2, 32, 0.5, 2), [rows[0]])
}

///|
test "threshold plateaus include both endpoints and brackish river fraction one" {
  let p = line([Some(35), Some(0.1), Some(0.1), Some(35)])
  let rows = transect(p, 0.1, 35, 1, 2, detail=true)
  assert_true(
    rows[0]
    is {
      "plume_km": Number(2, ..),
      "spans": [{ "start_km": Number(2, ..), "end_km": Number(4, ..), .. }],
      ..
    },
  )
  assert_true(rows[2] is { "fresh_fraction": Number(1, ..), .. })
  let included = transect(line([Some(7), Some(7)]), 0, 35, 0.8, 2)
  assert_true(included[0] is { "plume_km": Number(2, ..), .. })
  let single = transect(line([Some(30), Some(28), Some(32)]), 0, 35, 0.2, 3)
  assert_true(
    single[0]
    is {
      "plume_km": Number(0, ..),
      "spans": [{ "stations": Number(1, ..), .. }],
      ..
    },
  )
}

///|
test "missing, outside and long gaps stop intervals without extending them" {
  let points = line([
    Some(12),
    None,
    Some(10),
    Some(37),
    Some(12),
    Some(0),
    Some(11),
  ])
  let r = transect(points, 1, 35, 0.25, 2, detail=true)
  assert_true(
    r[0]
    is {
      "missing": Number(1, ..),
      "outside": Number(2, ..),
      "plume_km": Null,
      "spans": [
        { "end_type": String("missing"), .. },
        { "end_type": String("outside"), .. },
        _,
        _,
      ],
      ..
    },
  )
  assert_true(
    r[4]
    is {
      "fresh_fraction": Null,
      "status": String("outside"),
      "salinity": Number(37, ..),
      ..
    },
  )
  assert_true(r[5] is { "gradient_per_km": Null, .. })
  let g = transect(line([Some(10), Some(12)]), 0, 35, 0.25, 1)
  assert_true(
    g[0]
    is {
      "covered_km": Number(0, ..),
      "spans": [
        { "end_type": String("gap"), .. },
        { "start_type": String("gap"), .. },
      ],
      ..
    },
  )
}

///|
test "missing data and no threshold crossings are distinguished" {
  let empty = transect(line([None, None]), 0, 35, 0.2, 2)
  assert_true(empty[0] is { "plume_km": Null, "spans": [], .. })
  let saline = transect(line([Some(30), Some(35)]), 0, 35, 0.2, 2)
  assert_true(saline[0] is { "plume_km": Number(0, ..), "spans": [], .. })
}

///|
test "invalid endmembers, sample ordering and nonfinite arguments fail" {
  let p = line([Some(20), Some(21)])
  reject(() => ignore(transect([p[0], p[0]], 0, 35, 0.5, 2)))
  reject(() => ignore(transect(p, 32, 32, 0.5, 2)))
  reject(() => ignore(transect(p, 30, 30.001, 0.5, 2)))
  reject(() => ignore(transect(p, 0, 35, 0, 2)))
  reject(() => ignore(transect(p, 0, 35, 1.1, 2)))
  reject(() => ignore(transect(p, 0, 35, 0.2, 0)))
  reject(() => ignore(transect(line([Some(0.0 / 0.0), None]), 0, 35, 0.2, 1)))
}

///|
test "Knudsen volume and salt close for nonzero river salinity" {
  let q = exchange(200, 2, 32, 22).unwrap()
  assert_eq(q.inflow_m3_s, 400.0)
  assert_eq(q.outflow_m3_s, 600.0)
  assert_eq(q.volume_residual_m3_s, 0.0)
  assert_eq(q.salinity_flux_residual_m3_s, 0.0)
  assert_true(exchange(0, 0, 30, 20) is None)
  assert_true(exchange(2, 0, 30, 29.9999) is None)
  assert_true(exchange(100, 5, 32, 4) is None)
  assert_true(exchange(100, 0, 20, 21) is None)
}

///|
test "decimal thresholds and spacing keep whole spans and adjacent crossings" {
  let points : Array[Station] = [
    { km: 0.3, salinity: Some(27.94), },
    { km: 0.4, salinity: Some(27.94), },
    { km: 0.5, salinity: Some(20), },
    { km: 0.6, salinity: Some(30), },
  ]
  let rows = transect(points, 0.5, 34.8, 0.2, 0.1, detail=true)
  assert_true(
    rows[1]
    is { "fresh_fraction": Number(0.2, ..), "status": String("plume"), .. },
  )
  guard rows[0]
    is {
      "covered_km": Number(dx, ..),
      "plume_km": Number(length, ..),
      "spans": [{ "end_type": String("crossing"), .. }],
      ..
    } else {
    fail("span")
  }
  assert_true((dx - 0.3).abs() < 1.0e-12 && (length - 0.2794).abs() < 1.0e-12)
  let over = transect(points, 0.5, 34.8, 0.2, 0.099999999)
  assert_true(over[0] is { "covered_km": Number(0, ..), .. })
  let close = transect(
    line([Some(27.94000001), Some(27.93999999)]),
    0.5,
    34.8,
    0.2,
    2,
    detail=true,
  )
  assert_true(close[1] is { "status": String("ambient"), .. })
  assert_true(close[2] is { "status": String("plume"), .. })
}
