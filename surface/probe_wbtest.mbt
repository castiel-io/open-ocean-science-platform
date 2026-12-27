///|
fn science_grid(x : Int32, h : Double) -> Json {
  {
    "level": 6,
    "x": Json(x),
    "y": 64,
    "heights_m": Json(Array::make(9, h)),
    "values": [
      [8, 9, 10, 11, 12, 13, 14, 15, 16],
      [6, 7, 8, 9, 10, 11, 12, 13, 14],
    ],
  }
}

///|
fn science_probe(x : Int32, h : Double) -> Json raise {
  let q : Json = {
    "op": "probe",
    "n": 3,
    "origin_m": [6372000, 0, 0],
    "direction": [-4, 0, 0],
    "depths_m": [10, 100],
    "grids": [science_grid(x, h)],
  }
  execute(q.stringify())
}

///|
test "ray measures true distance and retains a scalar lying on the seabed" {
  guard science_probe(128, -100)
    is {
      "terrain": { "value": Number(-100, ..), "distance_m": Number(t, ..), .. },
      "layers": Array(
        [
          {
            "hit": { "value": Number(8, ..), "distance_m": Number(a, ..), .. },
            ..
          },
          {
            "hit": { "value": Number(6, ..), "distance_m": Number(b, ..), .. },
            ..
          },
        ],
      ),
      ..
    } else {
    fail("Expected surface and two layers.")
  }
  assert_true(
    (t - 1100).abs() < 1.0e-7 &&
    (a - 1010).abs() < 1.0e-7 &&
    (b - t).abs() < 1.0e-7,
  )
}

///|
test "masked and back-facing fields do not return a science result" {
  assert_true(
    science_probe(128, -99)
    is { "layers": Array([{ "hit": Object(_), .. }, { "hit": Null, .. }]), .. },
  )
  assert_true(
    science_probe(128, 0)
    is {
      "terrain": Object(_),
      "layers": Array([{ "hit": Null, .. }, { "hit": Null, .. }]),
      ..
    },
  )
  assert_true(
    science_probe(0, -100)
    is {
      "terrain": Null,
      "layers": Array([{ "hit": Null, .. }, { "hit": Null, .. }]),
      ..
    },
  )
}

///|
test "the section along a shared edge has one vertex per node and respects its budget" {
  let q : Json = {
    "op": "slice",
    "normal": [0, 0, 5],
    "offset_m": 0,
    "n": 3,
    "depths_m": [10, 100],
    "grids": [science_grid(128, -60)],
  }
  guard execute(q.stringify())
    is {
      "terrain": { "segments": Array([_, _]), "points": Array([_, _, _]), .. },
      "layers": Array(
        [{ "segments": Array([_, _]), .. }, { "segments": Array([]), .. }],
      ),
      ..
    } else {
    fail("Expected a section.")
  }
  guard q is Object(f) else { fail("Expected a request.") }
  let patch = joined_patch(f)
  rejected(() => ignore(patch.slice({ x: 0, y: 0, z: 1, }, 0, 0, 1)))
}

///|
test "invalid plane, malformed query and zero direction are rejected" {
  for
    q in [
      "{\"op\":\"slice\",\"n\":3,\"grids\":[],\"normal\":[0,0,0],\"offset_m\":0}",
      "{\"op\":\"slice\",\"n\":3,\"grids\":[],\"normal\":[1,0,0],\"offset_m\":7000001}",
      "{\"op\":\"probe\",\"n\":3,\"grids\":[],\"origin_m\":[0,0,0],\"direction\":[0,0,0]}",
      "{\"op\":\"slice\",\"n\":3,\"grids\":[],\"normal\":[1,0,0],\"offset_m\":0,\"extra\":1}",
    ] {
    rejected(() => ignore(execute(q)))
  }
}
