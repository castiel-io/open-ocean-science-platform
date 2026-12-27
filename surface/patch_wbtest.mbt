///|
fn patch_grid(t : Tile, v : Double) -> Json {
  {
    "level": Json(t.level),
    "x": Json(t.x),
    "y": Json(t.y),
    "heights_m": Json(Array::make(9, v)),
  }
}

///|
fn patch_fixture(grids : Array[Json]) -> Json raise {
  let q : Json = {
    "op": "patch",
    "origin_m": [8000000, 0, 0],
    "n": 3,
    "grids": Json::array(grids),
  }
  execute(q.stringify())
}

///|
test "a coarse side meets both fine tiles using the actual measured midpoints" {
  let a = patch_grid(Tile::new(1, 2, 1), -200)
  let b = patch_grid(Tile::new(2, 6, 2), -300)
  let c = patch_grid(Tile::new(2, 6, 3), -300)
  let q = patch_fixture([a, b, c])
  assert_true(q == patch_fixture([c, a, b]))
  guard q
    is {
      "splits": Number(2, ..),
      "terrain": { "values": Array(v), "triangles": Array(faces), .. },
      "tiles": Array(
        [
          { "indices": Array(left), .. },
          { "indices": Array(right), .. },
          { "indices": Array(coarse), .. },
        ],
      ),
      ..
    } else {
    fail("Expected three tiles.")
  }
  assert_eq(v.length(), 21)
  assert_eq(faces.length(), 26)
  assert_true(
    left[0] == coarse[2] && left[6] == coarse[5] && right[6] == coarse[8],
  )
  guard coarse[5] is Number(k, ..) else { fail("Expected a node.") }
  assert_true(v[k.to_int()] == Json(-300))
}

///|
test "all root tiles form a single closed sphere through both poles and the date line" {
  let grids = []
  for i in 0..<8 {
    grids.push(patch_grid(Tile::new(0, i % 4, i / 4), -60))
  }
  guard patch_fixture(grids)
    is {
      "terrain": { "values": Array(nodes), "triangles": Array(faces), .. },
      ..
    } else {
    fail("Expected a shell.")
  }
  assert_eq(nodes.length(), 26)
  assert_eq(faces.length(), 48)
  let edges : Map[String, Int32] = Map([])
  for face in faces {
    guard face is Array([Number(i, ..), Number(j, ..), Number(k, ..)]) else {
      fail("Invalid face.")
    }
    for (a, b) in [(i, j), (j, k), (k, i)] {
      let key = edge_key(a.to_int(), b.to_int())
      edges[key] = edges.get(key).unwrap_or(0) + 1
    }
  }
  assert_eq(edges.length(), 72)
  for _, count in edges {
    assert_eq(count, 2)
  }
}

///|
test "source resampling preserves corners and missing data and masks the seafloor" {
  let raw : Json = {
    "op": "patch",
    "origin_m": [6371001, 0, 0],
    "n": 3,
    "depths_m": [5, 30],
    "grids": [
      {
        "level": 0,
        "x": 2,
        "y": 1,
        "heights_m": [-10, -20, -30, -20, -30, -40, -50, -50, -50],
        "values": [[1, 2, 3, 4, null, 6, 7, 7, 7], [1, 2, 3, 4, 5, 6, 7, 7, 7]],
      },
    ],
    "coverage": [
      {
        "tile": { "level": 1, "x": 4, "y": 2 },
        "source": { "level": 0, "x": 2, "y": 1 },
      },
      { "tile": { "level": 1, "x": 5, "y": 2 }, "source": null },
    ],
  }
  guard execute(raw.stringify())
    is {
      "terrain": { "values": Array(z), .. },
      "layers": Array([{ "values": Array(a), .. }, { "values": Array(b), .. }]),
      "missing": Array([_]),
      ..
    } else {
    fail("Missing fields.")
  }
  assert_true(z[4] == Json(-20))
  assert_true(a[0] == Json(1) && a[1] == Json(1.5) && a[4] is Null)
  assert_true(b[0] is Null && b[8] == Json(5))
}

///|
test "inconsistent heights, overlap, level gaps and invalid samples fail" {
  let a = patch_grid(Tile::new(0, 1, 0), -20)
  let b = patch_grid(Tile::new(0, 2, 0), -30)
  let c = patch_grid(Tile::new(1, 2, 0), -20)
  let d = patch_grid(Tile::new(2, 8, 0), -20)
  for
    query in [
      [a, a],
      [a, b],
      [a, c],
      [a, d],
      [patch_grid(Tile::new(1, 1, 1), 20000)],
    ] {
    rejected(() => ignore(patch_fixture(query)))
  }
  rejected(() => ignore(patch_depths(Some([10, 10]))))
  rejected(() => ignore(patch_depths(Some([12001]))))
}
