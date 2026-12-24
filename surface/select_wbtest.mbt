///|
fn camera_fixture() -> Camera {
  {
    origin_m: triple(12000000, 0, 0),
    direction: triple(-1, 0, 0),
    up: triple(0, 0, 1),
    fov_y_deg: 55,
    width: 1280,
    height: 720,
    near_m: 1,
    far_m: 50000000,
    min_m: -12000,
    max_m: 10000,
  }
}

///|
test "camera excludes back, side and depth planes but accepts the optical axis" {
  let c = camera_fixture()
  let v = c.volume()
  let front = locate(10, 0, 0)
  assert_true(v.classify(front) is Candidate(_))
  assert_true(v.classify(locate(10, 180, 0)) is BehindHorizon)
  assert_true(v.classify(locate(10, 0, 45)) is OutsideFrustum)
  let outside = { ..c, direction: triple(1, 0, 0), }
  assert_eq(outside.select().tiles.length(), 0)
  let near = { ..c, near_m: 8000000, }
  let far = { ..c, far_m: 5000000, }
  assert_true(near.volume().classify(front) is OutsideFrustum)
  assert_true(far.volume().classify(front) is OutsideFrustum)
}

///|
test "a horizon tangent survives and high samples can clear a lower horizon" {
  let c = {
    ..camera_fixture(),
    origin_m: triple(2 * @globe.RADIUS_M, 0, 0),
    min_m: 0,
    max_m: 0,
  }
  let v = c.volume()
  assert_true(v.classify(locate(14, 60, 0)) is Candidate(_))
  assert_true(v.classify(locate(14, 61, 0)) is BehindHorizon)
  let raised = { ..c, max_m: 10000, }
  assert_true(raised.volume().classify(locate(14, 61, 0)) is Candidate(_))
}

///|
test "work and count limits preserve coverage of the optical axis" {
  let c = camera_fixture()
  let r = c.select(tile_px=1, max_checks=11)
  assert_eq(r.checks, 8)
  assert_true(r.work_limited > 0)
  for limit in [8, 15, 32, 64, 100, 256] {
    let s = c.select(tile_px=1, max_tiles=limit, max_checks=2000)
    assert_true(s.tiles.length() <= limit && s.checks <= 2000)
    assert_true(s.tile_limited + s.balance_limited + s.work_limited > 0)
    let mut found = 0
    for item in s.tiles {
      let tile = item.tile
      if tile.key() == locate(tile.level, 0, 0).key() {
        found += 1
      }
      ignore(tile.mesh(3, Array::make(9, Some(0.0)), stitch=item.stitch))
    }
    assert_eq(found, 1)
  }
}

///|
test "detail follows resolution, height and zoom" {
  let c = camera_fixture()
  let small = { ..c, width: 320, height: 180, }
  let close = { ..c, origin_m: triple(7000000, 0, 0), }
  fn deepest(s : Selection) -> Int32 {
    let mut n = 0
    for t in s.tiles {
      n = n.max(t.tile.level)
    }
    n
  }
  let medium = c.select()
  assert_true(deepest(medium) > deepest(small.select()))
  assert_true(deepest(close.select()) > deepest(medium))
  assert_true(deepest(c.select(max_level=1)) == 1)
  assert_true(medium.horizon_culled > 0 && medium.frustum_culled > 0)
}

///|
test "invalid camera geometry and budgets fail before subdivision" {
  let c = camera_fixture()
  for
    p in [
      { ..c, up: triple(1, 0, 0), },
      { ..c, direction: triple(0, 0, 0), },
      { ..c, width: 0, },
      { ..c, height: 32769, },
      { ..c, fov_y_deg: 180, },
      { ..c, near_m: 0, },
      { ..c, far_m: c.near_m, },
      { ..c, min_m: 10, max_m: 1, },
      { ..c, origin_m: triple(0, 0, 0), },
      { ..c, min_m: 0.0 / 0.0, },
    ] {
    rejected(() => ignore(p.select()))
  }
  rejected(() => ignore(c.select(max_tiles=7)))
  rejected(() => ignore(c.select(max_level=17)))
  rejected(() => ignore(c.select(max_checks=32769)))
  rejected(() => ignore(c.select(tile_px=0)))
}

///|
test "bounded view requests preserve the depth and tile constraints" {
  let req : Json = {
    "op": "view",
    "origin_m": [12000000, 0, 0],
    "direction": [-1, 0, 0],
    "up": [0, 0, 1],
    "fov_y_deg": 55,
    "width": 1280,
    "height": 720,
    "max_checks": 8,
    "max_tiles": 8,
  }
  let response = execute(req.stringify())
  assert_true(
    response
    is {
      "kind": String("view"),
      "checks": Number(8, ..),
      "tiles": Array(_),
      ..
    },
  )
  rejected(() => ignore(execute("{\"op\":\"view\",\"width\":2}")))
}
