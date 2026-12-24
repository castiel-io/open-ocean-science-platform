///|
fn cast(index : Int32, lon : Double, pressure : Double) -> @argo.Profile {
  {
    index,
    wmo: "1234567",
    cycle: 3,
    direction: "A",
    mode: "D",
    scheme: if index == 0 {
      "Primary sampling"
    } else {
      "Secondary sampling"
    },
    lat: 0,
    lon,
    position_qc: 1,
    time_qc: 8,
    juld: 100,
    slots: 1,
    status: "included",
    levels: [
      {
        index: 0,
        p_dbar: pressure,
        t90_c: 15,
        sp: 35,
        p_error: 1,
        t_error: 0.1,
        sp_error: 0.1,
      },
    ],
    rejected: [],
  }
}

///|
test "one position combines only accepted levels and produces the sampling geometry" {
  let first = cast(0, 180, 1)
  let other = cast(1, -180, 7)
  let coast = Coastline::new([[p(170, 0), p(-170, 0)]])
  let doc = associate([first, other], Some(coast), Some(response(180, 0)))
  assert_true(
    doc
    is {
      "kind": String("terrain"),
      "wmo": String("1234567"),
      "levels": Number(2, ..),
      "etopo1": { "status": String("check"), .. },
      "coast": { "segments": Number(1, ..), .. },
      "etopo1_request": { "geometry": { "points": Array(points), .. }, .. },
      ..
    } &&
    points.length() == 10,
  )
  let ignored = { ..other, status: "excluded_mode", mode: "R", levels: [], }
  let partial = associate([first, ignored], None, None)
  assert_true(
    partial is { "levels": Number(1, ..), "etopo1": Null, "coast": Null, .. },
  )
  let empty = { ..first, status: "no_eligible_data", levels: [], }
  let none = associate([empty], None, Some(response(180, 0)))
  assert_true(
    none
    is {
      "deepest_m": Null,
      "etopo1": { "status": String("no_valid_profile"), .. },
      ..
    },
  )
  let polar = associate([{ ..first, lat: 90, }], Some(coast), None)
  assert_true(polar is { "etopo1_request": Null, "coast": Object(_), .. })
}

///|
test "avoid assigning a patch to a different site or float" {
  let first = cast(0, 0, 10)
  let other = cast(1, 0, 20)
  expect_error(() => {
    ignore(associate([first, { ..other, lon: 1, }], None, None))
  })
  expect_error(() => {
    ignore(associate([first, { ..other, wmo: "1111111", }], None, None))
  })
  expect_error(() => {
    ignore(associate([first, { ..other, direction: "D", }], None, None))
  })
  expect_error(() => {
    ignore(associate([{ ..first, position_qc: 8, }], None, None))
  })
  expect_error(() => ignore(associate([first], None, Some(response(0, 1)))))
  expect_error(() => ignore(profile(b"")))
}
