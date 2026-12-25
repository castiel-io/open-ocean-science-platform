///|
fn location(x : Double, y : Double, code : Int32) -> Position {
  { lon: x, lat: y, position_qc: code, }
}

///|
test "great-circle distance is defined beyond the cutoff, including antipodes" {
  let a = near("0,0,5")
  guard a.distance_km(90, 0) is Some(q) else { fail("quarter circle") }
  guard a.distance_km(180, 0) is Some(h) else { fail("antipode") }
  assert_true((q - 10007.543398010286).abs() < 1.0e-8)
  assert_true((2.0 * q - h).abs() < 1.0e-8)
  assert_false(a.contains(90, 0))
  let edge : Near = { lon: 0, lat: 0, radius_km: q, }
  assert_true(edge.contains(90, 0))
  assert_eq(edge.search([location(90, 0, 1)]).length(), 1)
}

///|
test "zero radius at a pole and on both representations of the antimeridian" {
  let ps = [
    location(-180, 0, 1),
    location(180, 0, 1),
    location(179.99, 0, 1),
    location(-73, 90, 1),
    location(30, 90, 1),
    location(0, -90, 1),
  ]
  let db = SpatialIndex::new(ps)
  for raw in ["180,0,0", "-180,0,0"] {
    assert_eq(db.search(near(raw)).map(x => x.index), [0, 1])
  }
  assert_eq(db.search(near("83,90,0")).map(x => x.index), [3, 4])
  assert_eq(db.search(near("-5,-90,0")).map(x => x.index), [5])
  assert_eq(db.search(near("0,0,21000")).length(), 6)
  let east = near("180,0,5")
  let west = near("-180,0,5")
  assert_eq(
    east.distance_km(179.989, -0.003),
    west.distance_km(179.989, -0.003),
  )
  let across = near("179.989,-0.003,5")
  assert_eq(across.distance_km(-180, 0), across.distance_km(180, 0))
}

///|
test "search crosses longitude discontinuity and preserves tied source order" {
  let a = near("179.9,0,30")
  let ps = [
    location(-179.9, 0, 1),
    location(179.9, 0, 1),
    location(-179.9, 0, 1),
    location(179.5, 0, 1),
  ]
  let hits = a.search(ps)
  assert_eq(hits.map(x => x.index), [1, 0, 2])
  assert_true((hits[1].distance_km - 22.2389853289).abs() < 1.0e-8)
}

///|
test "only accepted positions are searchable; estimates must be requested" {
  let ps = [
    location(0, 0, 4),
    location(0, 0, 8),
    location(0, 0, 9),
    location(0, 0, 1),
    location(360, 0, 1),
    location(0, 91, 8),
    location(0.0 / 0.0, 0, 1),
    location(0, 1.0 / 0.0, 1),
  ]
  let a = near("0,0,20000")
  assert_eq(a.search(ps).map(x => x.index), [3])
  assert_eq(a.search(ps, include_estimated=true).map(x => x.index), [1, 3])
  assert_eq(a.search([]).length(), 0)
  assert_true(a.distance_km(181, 0) is None)
  assert_true(a.distance_km(0, 0.0 / 0.0) is None)
}

///|
test "invalid centres, radii and syntax" {
  for
    text in [
      "0,0", "1,2,x", "0,0,-1", "181,0,1", "0,-91,1", "0,0,1,0", "0,0,NaN", "0,0,Infinity",
    ] {
    let bad = try {
      ignore(near(text))
      false
    } catch {
      _ => true
    }
    assert_true(bad)
  }
  for r in [-1.0, 0.0 / 0.0, 1.0 / 0.0] {
    let area : Near = { lon: 0, lat: 0, radius_km: r, }
    assert_false(area.contains(0, 0))
    assert_eq(area.search([location(0, 0, 1)]).length(), 0)
  }
}

///|
test "indexed search agrees with a scan at high latitude and on grid edges" {
  let ps : Array[Position] = []
  for i in 0..<73 {
    for j in 0..<37 {
      ps.push(location((i * 5 - 180).to_double(), (j * 5 - 90).to_double(), 1))
    }
  }
  let db = SpatialIndex::new(ps)
  let tiny = near("142.6,11.2,0.1").cell_filter()
  assert_false(tiny(-1))
  assert_false(tiny(36 * 72))
  assert_true(tiny(20 * 72 + 64))
  assert_false(tiny(19 * 72 + 64))
  for
    raw in [
      "178.5,77,1500", "-65,89,120", "-177,-80,900", "0,0,0", "-20,45,600", "165,60,10000",
      "179.999999,5,0.1", "-180,-45,0", "180,0,100", "-155,5,20016",
    ] {
    let a = near(raw)
    let selected = db.search(a)
    let expected = ps.filter(p => a.contains(p.lon, p.lat)).length()
    assert_eq(selected.length(), expected)
    for i, h in selected {
      assert_true(a.contains(ps[h.index].lon, ps[h.index].lat))
      if i > 0 {
        let prev = selected[i - 1]
        assert_true(
          prev.distance_km < h.distance_km ||
          (prev.distance_km == h.distance_km && prev.index < h.index),
        )
      }
    }
  }
}
