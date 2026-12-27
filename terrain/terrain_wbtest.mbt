///|
fn expect_error(action : () -> Unit raise) -> Unit raise {
  let rejected = try {
    action()
    false
  } catch {
    _ => true
  }
  assert_true(rejected)
}

///|
fn p(lon : Double, lat : Double) -> Point {
  { lon, lat, }
}

///|
test "finite arc endpoints, date line, pole and duplicate vertices" {
  let coast = Coastline::new([[p(170, 0), p(170, 0), p(-170, 0)]])
  assert_eq(coast.segments(), 1)
  for
    (x, y, d) in [
      (180.0, 1.0, 1.0),
      (-180.0, -1.0, 1.0),
      (169.0, 0.0, 1.0),
      (-167.0, 0.0, 3.0),
      (0.0, 0.0, 170.0),
      (180.0, 90.0, 90.0),
    ] {
    assert_true(
      (coast.nearest(x, y).distance_km - 6371.0 * RAD * d).abs() < 1.0e-8,
    )
  }
  let polar = Coastline::new([[p(-90, 80), p(90, 80)]])
  for x in [0.0, 45.0, -160.0] {
    let hit = polar.nearest(x, 90)
    assert_true(hit.distance_km < 1.0e-8)
    assert_eq(hit.lon, 0.0)
    assert_eq(hit.lat, 90.0)
  }
  expect_error(() => ignore(coast.nearest(0, 91)))
  expect_error(() => ignore(Coastline::new([[p(-180, 0), p(180, 0)]])))
  expect_error(() => ignore(Coastline::new([[p(0, 0), p(180, 0)]])))
  expect_error(() => ignore(Coastline::new([[p(1, 0), p(0, 0.0 / 0.0)]])))
}

///|
fn shape(split~ : Int32 = 2, end~ : Double = 20.0) -> Bytes {
  let b = @buffer.Buffer()
  fn bounds() {
    for x in [-20.0, 0.0, 20.0, 0.0] {
      b.write_double_le(x)
    }
  }
  b.write_int_be(9994)
  b.write_bytesview(Bytes::make(20, 0))
  b.write_int_be(112)
  b.write_int_le(1000)
  b.write_int_le(3)
  bounds()
  b.write_bytesview(Bytes::make(32, 0))
  b.write_int_be(1)
  b.write_int_be(58)
  b.write_int_le(3)
  bounds()
  b.write_int_le(2)
  b.write_int_le(4)
  b.write_int_le(0)
  b.write_int_le(split)
  for x in [-20.0, -10.0, 10.0, end] {
    b.write_double_le(x)
    b.write_double_le(0.0)
  }
  b.to_bytes()
}

///|
test "shapefile part boundaries never create connecting edges" {
  let b = shape()
  let coast = shapefile(b)
  assert_eq(coast.segments(), 2)
  let hit = coast.nearest(1, 0)
  assert_eq(hit.segment, 1)
  assert_true((hit.lon - 10.0).abs() < 1.0e-9)
  assert_true((hit.distance_km - 9.0 * RAD * 6371.0).abs() < 1.0e-8)
  for i in 0..<b.length() {
    expect_error(() => ignore(shapefile(b[:i].to_owned())))
  }
  for split in [-1, 0, 1, 3, 4, 2147483647] {
    expect_error(() => ignore(shapefile(shape(split~))))
  }
  for x in [21.0, 0.0 / 0.0, 1.0 / 0.0] {
    expect_error(() => ignore(shapefile(shape(end=x))))
  }
}

///|
test "strict comparison with the shallowest of nine submerged cells" {
  let values = [-30.0, -35.0, -42.0, -47.0, -40.0, -33.0, -45.0, -39.0, -38.0]
  let grid = Grid::new(values)
  values[0] = 0.0
  let result = grid.check([5.0, 20.0, 10.0])
  assert_eq(result.nearest_m, Some(40.0))
  assert_eq(result.min_m, Some(30.0))
  assert_eq(result.max_m, Some(47.0))
  assert_eq(result.margin_m, Some(10.0))
  assert_eq(result.status, "above_all_nine")
  assert_eq(grid.check([30.0]).status, "check")
  assert_eq(grid.check([50.0]).margin_m, Some(-20.0))
  assert_eq(grid.check([]).status, "no_valid_profile")
  assert_true(grid.check([]).margin_m is None)
  for z in [-0.5, 12001.0, 1.0 / 0.0, 0.0 / 0.0] {
    expect_error(() => ignore(grid.check([z])))
  }
}

///|
test "mixed and dry terrain cannot yield a margin" {
  let values = Array::make(9, -10.0)
  values[4] = 0.0
  let mixed = Grid::new(values).check([1.0])
  assert_eq(mixed.status, "mixed")
  assert_eq(mixed.wet_cells, 8)
  assert_true(mixed.nearest_m is None && mixed.margin_m is None)
  let dry = Grid::new(Array::make(9, 10.0)).check([5.0])
  assert_eq(dry.status, "dry")
  assert_true(dry.min_m is None && dry.max_m is None)
  expect_error(() => ignore(Grid::new(Array::make(8, 0.0))))
  expect_error(() => ignore(Grid::new(Array::make(9, 0.0 / 0.0))))
}

///|
fn response(lon : Double, lat : Double, issue~ : String = "") -> String raise {
  let samples : Array[Json] = []
  for i, p in etopo1_points(lon, lat) {
    let j = if issue == "duplicate" && i == 5 { 4 } else { i }
    let value = if issue == "disagree" && i == 9 {
      "-6"
    } else if issue == "missing" {
      "NoData"
    } else {
      "-5.0"
    }
    samples.push({
      "locationId": Json(j),
      "value": Json(value),
      "resolution": Json(if issue == "resolution" { 1.0 } else { 1.0 / 60.0 }),
      "location": {
        "x": Json(p.lon),
        "y": Json(p.lat),
        "spatialReference": {
          "wkid": Json(if issue == "crs" { 3857 } else { 4326 }),
        },
      },
    })
  }
  let doc : Json = { "samples": Json(samples.rev()) }
  doc.stringify()
}

///|
test "georeferencing, sample identities and nearest-neighbour cross-check" {
  let points = etopo1_points(-180, 0)
  assert_true(points[0].lon > 179 && points[0].lat < 0)
  assert_eq(points[4].lon, -180.0)
  let payload = response(180, 0)
  assert_eq(etopo1(payload, -180, 0).check([2]).margin_m, Some(3.0))
  expect_error(() => ignore(etopo1(payload, 179, 0)))
  expect_error(() => ignore(etopo1(payload, 180, 0.001)))
  for issue in ["duplicate", "disagree", "missing", "resolution", "crs"] {
    expect_error(() => ignore(etopo1(response(0, 0, issue~), 0, 0)))
  }
  expect_error(() => ignore(etopo1_points(0, 89.9999)))
  expect_error(() => ignore(etopo1_points(0, -90)))
  assert_eq(grid_index(0.5 / 60.0), 0)
  assert_eq(grid_index(-1.5 / 60.0), -2)
}
