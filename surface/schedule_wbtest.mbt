///|
fn cache_test_set(tiles : Array[Tile]) -> Selection raise {
  let s = camera_fixture().select(max_checks=8)
  let values : Array[VisibleTile] = tiles.map(t => {
    tile: t,
    span_px: 10,
    stitch: [],
  })
  { ..s, tiles: values, }
}

///|
test "request one shared root first, never count a download as visible" {
  let a = Tile::new(3, 4, 2)
  let b = Tile::new(3, 5, 2)
  let root = Tile::new(0, 0, 0)
  let s = cache_test_set([a, b])
  let start = schedule_tiles(s, 16, 1, 2, [], [])
  guard start
    is {
      "covered": Number(0, ..),
      "load": Array([first]),
      "queued": Number(2, ..),
      ..
    } else {
    fail("Expected one root before detail.")
  }
  assert_true(first == root.key())
  let next = schedule_tiles(s, 16, 2, 2, [], [root])
  guard next
    is {
      "wait": Array([w]),
      "load": Array([f]),
      "coverage": Array([{ "source": Null, .. }, ..]),
      ..
    } else {
    fail("Expected one additional load.")
  }
  assert_true(w == root.key() && f == a.key())
  let ready = schedule_tiles(s, 16, 0, 2, [root], [a])
  assert_true(
    ready
    is {
      "covered": Number(2, ..),
      "exact": Number(0, ..),
      "keep": Array([_]),
      "wait": Array([_]),
      "load": Array([]),
      ..
    },
  )
}

///|
test "fallback chooses the nearest resident ancestor and does not duplicate keys" {
  let a = Tile::new(3, 4, 2)
  let b = Tile::new(3, 5, 2)
  let parent = a.parent().unwrap()
  let root = Tile::new(0, 0, 0)
  let s = cache_test_set([b, a])
  let frame = schedule_tiles(s, 16, 3, 3, [root, parent, a], [])
  guard frame
    is {
      "keep": Array([ka, kp, kr]),
      "coverage": Array([{ "source": sa, .. }, { "source": sb, .. }]),
      "load": Array([load]),
      "covered": Number(2, ..),
      "exact": Number(1, ..),
      ..
    } else {
    fail("Expected one perfect hit and one fallback.")
  }
  assert_true(ka == a.key() && kp == parent.key() && kr == root.key())
  assert_true(sa == a.key() && sb == parent.key() && load == b.key())
  let same = schedule_tiles(cache_test_set([root]), 16, 4, 4, [], [])
  assert_true(same is { "load": Array([_]), "queued": Number(0, ..), .. })
}

///|
test "shrink drops stale downloads and evicts the least recently used unpinned entry" {
  let a = Tile::new(3, 4, 2)
  let b = Tile::new(3, 5, 2)
  let c = Tile::new(3, 6, 2)
  let pending = [c, b, a]
  let resident : Array[Tile] = Array::makei(15, x => { level: 3, x, y: 5, })
  let old = resident[14]
  let root = Tile::new(0, 0, 0)
  resident.push(root)
  let frame = schedule_tiles(
    cache_test_set([a, b]),
    16,
    4,
    1,
    resident,
    pending,
  )
  guard frame
    is {
      "wait": Array([w]),
      "cancel": Array([_, _]),
      "evict": Array([e]),
      "keep": Array([k, ..]),
      "used": Number(16, ..),
      "load": Array([]),
      ..
    } else {
    fail("Unexpected retention.")
  }
  assert_true(w == a.key() && e == old.key() && k == root.key())
}

///|
test "cache input requires disjoint typed keys, a view and valid budgets" {
  let view : Json = {
    "op": "view",
    "origin_m": [12000000, 0, 0],
    "direction": [-1, 0, 0],
    "up": [0, 0, 1],
    "width": 640,
    "height": 320,
    "fov_y_deg": 60,
  }
  let keys = Json::array([Tile::new(0, 1, 1).key()])
  let req : Json = {
    "op": "schedule",
    "view": view,
    "capacity": 16,
    "max_loads": 1,
    "max_pending": 4,
    "resident": [],
    "pending": keys,
  }
  guard req is Object(f) else { fail("Expected a request.") }
  assert_true(execute(req.stringify()) is { "kind": String("schedule"), .. })
  for
    (name, v) in [
      ("capacity", Json(15)),
      ("capacity", Json(2049)),
      ("max_loads", Json(65)),
      ("max_pending", Json(0)),
      ("resident", keys),
      ("view", Json("view")),
      ("pending", Json::array([{ "level": 0, "x": 4, "y": 0 }])),
      ("pending", Json::array([{ "level": 0, "x": 2, "y": 0, "r": 1 }])),
      ("extra", Json(true)),
    ] {
    let bad = f.copy()
    bad[name] = v
    rejected(() => ignore(execute(Json::object(bad).stringify())))
  }
}
