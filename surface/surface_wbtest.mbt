///|
fn rejected(f : () -> Unit raise) -> Unit raise {
  let failed = try {
    f()
    false
  } catch {
    _ => true
  }
  assert_true(failed)
}

///|
fn triple(x : Double, y : Double, z : Double) -> Vec {
  { x, y, z, }
}

///|
fn close_vec(a : Vec, b : Vec) -> Unit raise {
  let d = a.offset(b, -1)
  assert_true(d.dot(d) < 1.0e-12)
}

///|
test "children, parent and seam neighbors agree at every level" {
  for level in 0..<=16 {
    let width = 4 << level
    let t = locate(level, 180, 0)
    assert_eq(t.x, 0)
    assert_eq(t.key(), locate(level, -180, 0).key())
    assert_eq(t.neighbors()[0].x, width - 1)
    assert_eq(t.neighbors()[0].neighbors()[1].key(), t.key())
    for child in t.children() {
      assert_eq(child.parent().unwrap().key(), t.key())
    }
    assert_eq(t.children().length(), if level == 16 { 0 } else { 4 })
    let pole = locate(level, -94, 90)
    assert_eq(pole.x, width / 2)
    assert_eq(pole.y, width / 2 - 1)
    assert_eq(pole.neighbors()[3].x, 0)
    assert_eq(pole.neighbors()[3].neighbors()[3].key(), pole.key())
    let south = locate(level, 140, -90)
    assert_eq(south.neighbors()[2].x, 0)
    assert_eq(south.y, 0)
  }
  let t = locate(0, -1.0e-14, 0)
  assert_eq(t.x, 1)
  assert_true(t.parent() is None)
  rejected(() => ignore(locate(-1, 0, 0)))
  rejected(() => ignore(Tile::new(17, 0, 0)))
  rejected(() => ignore(Tile::new(0, 4, 0)))
  rejected(() => ignore(locate(0, 0, 0.0 / 0.0)))
}

///|
test "all eight roots close at the poles and dateline with outward winding" {
  for y in 0..<2 {
    for x in 0..<4 {
      let a = Tile::new(0, x, y).mesh(5, Array::make(25, Some(-32.0)))
      let b = Tile::new(0, (x + 1) % 4, y).mesh(5, Array::make(25, Some(-32.0)))
      assert_eq(a.vertices_m.length(), 21)
      assert_eq(a.triangles.length(), 28)
      for j in 0..<5 {
        close_vec(
          a.vertices_m[a.sample_indices[j * 5 + 4]],
          b.vertices_m[b.sample_indices[j * 5]],
        )
      }
      for (u, v, w) in a.triangles {
        let p = a.vertices_m[u]
        let q = a.vertices_m[v]
        let r = a.vertices_m[w]
        assert_true(q.offset(p, -1).cross(r.offset(p, -1)).dot(p) > 0)
      }
    }
  }
}

///|
test "mixed resolution shares exact coarse chords across the date line" {
  let heights = Array::make(25, Some(-120.0))
  let coarse = Tile::new(1, 7, 2).mesh(5, heights)
  let fine = Tile::new(2, 0, 4).mesh(5, heights, stitch=["west", "south"])
  for i in 0..<3 {
    let j = 5 * i + 4
    let a = coarse.vertices_m[j]
    close_vec(a, fine.vertices_m[10 * i])
    if i < 2 {
      close_vec(
        a.offset(coarse.vertices_m[j + 5], 1).scale(0.5),
        fine.vertices_m[10 * i + 5],
      )
    }
  }
  let tile = Tile::new(2, 0, 4)
  rejected(() => ignore(tile.mesh(5, heights, stitch=["east"])))
  rejected(() => ignore(tile.mesh(5, heights, stitch=["west", "west"])))
  rejected(() => {
    ignore(tile.mesh(4, Array::make(16, Some(0.0)), stitch=["west"]))
  })
}

///|
test "no faces across missing nodes or inconsistent polar elevations" {
  let tile = Tile::new(2, 0, 4)
  let h = Array::make(9, Some(-100.0))
  h[4] = None
  let gap = tile.mesh(3, h)
  assert_eq(gap.sample_indices[4], -1)
  assert_eq(gap.triangles.length(), 0)
  h[4] = Some(-100)
  h[0] = None
  assert_eq(tile.mesh(3, h).triangles.length(), 6)
  assert_eq(tile.mesh(3, h, stitch=["west"]).sample_indices[3], -1)
  rejected(() => ignore(Tile::new(0, 0, 0).mesh(3, h)))
  h[1] = Some(-12001)
  rejected(() => ignore(tile.mesh(3, h)))
  rejected(() => ignore(tile.mesh(66, [])))
}

///|
test "nearest forward sphere root, tangent, interior, miss and normalized direction" {
  let r = @globe.RADIUS_M
  let x = triple(1, 0, 0)
  let eye = triple(r + 100, 0, 0)
  let hit = Ray::new(eye, x.scale(-20)).sphere().unwrap()
  assert_eq(hit.distance_m, 100.0)
  assert_eq(hit.elevation_m, 0.0)
  assert_true(Ray::new(eye, x).sphere() is None)
  let tangent = Ray::new(triple(-20, r, 0), x).sphere().unwrap()
  assert_eq(tangent.lon, 90.0)
  assert_eq(tangent.distance_m, 20.0)
  assert_true(Ray::new(triple(-20, r + 0.001, 0), x).sphere() is None)
  assert_eq(Ray::new(triple(0, 0, 0), x).sphere().unwrap().distance_m, r)
  assert_eq(Ray::new(triple(r, 0, 0), x).sphere().unwrap().distance_m, 0.0)
  rejected(() => ignore(Ray::new(eye, triple(0, 0, 0))))
  rejected(() => ignore(Ray::new(triple(1.0 / 0.0, 0, 0), x)))
}

///|
test "terrain picks face interiors, rejects back faces and preserves real depths" {
  let m = Tile::new(9, 500, 499).mesh(3, Array::make(9, Some(-200.0)))
  for i, (a, b, c) in m.triangles {
    let center = m.vertices_m[a]
      .offset(m.vertices_m[b], 1)
      .offset(m.vertices_m[c], 1)
      .scale(1.0 / 3.0)
    let ray = Ray::new(center.scale(2), center.scale(-1))
    let hit = ray.terrain(m).unwrap()
    assert_eq(hit.face, Some(i))
    close_vec(hit.point_m, center)
    assert_true(hit.elevation_m < -200)
    assert_true(Ray::new(center.scale(-2), center).terrain(m) is None)
    assert_true(Ray::new(center.scale(2), center).terrain(m) is None)
    assert_true(ray.sphere().unwrap().distance_m < hit.distance_m)
  }
  let mid = m.vertices_m[4]
  let v = Ray::new(mid.scale(2), mid.scale(-1)).terrain(m).unwrap()
  assert_true((v.elevation_m + 200).abs() < 1.0e-6)
}

///|
test "nearer terrain wins independently of face order" {
  let a = Tile::new(2, 8, 4)
  let low = a.mesh(3, Array::make(9, Some(-500.0)))
  let high = a.mesh(3, Array::make(9, Some(600.0)))
  let v = high.vertices_m[4]
  low.vertices_m.append(high.vertices_m)
  for (i, j, k) in high.triangles {
    low.triangles.push((i + 9, j + 9, k + 9))
  }
  let hit = Ray::new(v.scale(1.5), v.scale(-1)).terrain(low).unwrap()
  assert_true(hit.face.unwrap() >= 8)
  assert_true((hit.elevation_m - 600).abs() < 1.0e-6)
}

///|
test "bounded surface requests reject incomplete rays and invalid tiles" {
  let req : Json = {
    "op": "sphere",
    "origin_m": [7000000, 0, 0],
    "direction": [-1, 0, 0],
  }
  assert_true(
    execute(req.stringify())
    is { "hit": { "distance_m": Number(629000, ..), .. }, .. },
  )
  let mesh : Json = {
    "op": "mesh",
    "level": 2,
    "x": 8,
    "y": 4,
    "n": 2,
    "heights_m": [-10, 0, 0, 1],
  }
  assert_true(
    execute(mesh.stringify()) is { "triangles": Array([_, _]), "hit": Null, .. },
  )
  for
    bad in [
      "{\"op\":\"tile\",\"level\":0.5,\"lat\":0,\"lon\":0}", "{\"op\":\"tile\",\"level\":0,\"lat\":0,\"lon\":0,\"y\":7}",
      "{\"op\":\"sphere\",\"origin_m\":[0,0,0]}", "{\"op\":\"mesh\",\"level\":0,\"x\":0,\"y\":0,\"n\":2,\"heights_m\":[0,0,0,0],\"direction\":[1,0,0]}",
      "{\"op\":\"tile\",\"op\":\"sphere\"}", "null",
    ] {
    rejected(() => ignore(execute(bad)))
  }
}
