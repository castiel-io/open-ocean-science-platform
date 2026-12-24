///|
fn fixture(cycle : Int32, offset : Double, skip : Int32) -> Cast {
  let parcels : Array[@seawater.Parcel] = []
  for i in 0..<17 {
    if i == skip {
      continue
    }
    parcels.push({
      level: i,
      p_dbar: 50.0 * i.to_double(),
      sa_g_kg: 34.0 + offset * 0.1,
      ct_c: 20.0 - i.to_double() * 0.75 + offset,
    })
  }
  let section = @seawater.Section::new(parcels, 0.0).unwrap()
  {
    wmo: "1234567",
    cycle,
    profile: 0,
    primary: true,
    direction: "A",
    lon: 179.5,
    lat: 0.0,
    time_qc: 1,
    section,
  }
}

///|
test "order by cycle, preserve time flags, cross the date line" {
  let a = fixture(0, 0, -1)
  let second = fixture(12, 1, -1)
  let b = { ..second, lon: -179.5, time_qc: 8, profile: 2, }
  guard compare(b, a, [20, 0, 20]) is Some(c) else { fail("pair") }
  assert_eq(c.earlier.cycle, 0)
  assert_eq(c.later.cycle, 12)
  assert_eq(c.later.time_qc, 8)
  assert_eq(c.later.profile, 2)
  assert_true((c.separation_km - 111.19492664456).abs() < 1.0e-8)
  assert_eq(c.depths.map(x => x.depth_m), [20.0, 0.0, 20.0])
  assert_true(c.depths[0].earlier is Linear(0, 1, _))
  assert_true(c.depths[1].later is Sample(0, _))
  for r in c.depths {
    guard r.delta is Some(d) else { fail("change") }
    assert_true((d.ct_c - 1.0).abs() < 1.0e-12)
    assert_true((d.sa_g_kg - 0.1).abs() < 1.0e-12)
    assert_true(d.rho_kg_m3 < 0 && d.sigma0_kg_m3 < 0 && d.speed_m_s > 0)
  }
  assert_true(c.heat_delta_j_m2 is Some(h) && h > 0)
  assert_true(c.mld_delta_m is Some(_))
}

///|
test "a missing layer affects neither exact endpoints nor an earlier crossing" {
  let a = fixture(1, 0, -1)
  let b = fixture(2, 0, 4)
  let boundary = @seawater.depth_m(150, 0).unwrap()
  let c = compare(a, b, [boundary, 200, 900]).unwrap()
  assert_true(c.depths[0].later is Sample(3, _))
  assert_true(c.depths[0].delta is Some(d) && d.ct_c == 0)
  assert_true(c.depths[1].earlier is Linear(_, _, _))
  assert_true(c.depths[1].later is Gap)
  assert_true(c.depths[1].delta is None)
  assert_true(c.depths[2].earlier is Outside && c.depths[2].later is Outside)
  assert_true(c.depths[2].delta is None)
  assert_true(c.heat_delta_j_m2 is None)
  assert_eq(c.mld_delta_m, Some(0.0))
}

///|
test "both reference depth and heat coverage may be unavailable" {
  let a = fixture(1, 0, 0)
  let b = fixture(2, 0, -1)
  let c = compare(a, b, [10.0, 100.0]).unwrap()
  assert_true(c.depths[0].earlier is Outside)
  assert_true(c.depths[0].delta is None)
  assert_true(c.depths[1].delta is Some(_))
  assert_true(c.mld_delta_m is None && c.heat_delta_j_m2 is None)
}

///|
test "reject unrelated, repeated or invalid casts" {
  let a = fixture(1, 0, -1)
  let b = fixture(2, 0, -1)
  for
    invalid in [
      { ..b, wmo: "1234568", },
      { ..b, direction: "D", },
      { ..b, primary: false, },
      { ..b, cycle: 1, },
      { ..b, cycle: -1, },
      { ..b, profile: -1, },
      { ..b, time_qc: 4, },
      { ..b, lon: 181.0, },
      { ..b, lat: 0.0 / 0.0, },
    ] {
    assert_true(compare(a, invalid, [20]) is None)
  }
  assert_true(pairs([a, a], []) is None)
  assert_true(pairs([{ ..b, wmo: "1.2", }], []) is None)
  assert_true(pairs([{ ..b, direction: "X", }], []) is None)
  for z in [-1.0, 0.0 / 0.0, 1.0 / 0.0] {
    assert_true(compare(a, b, [z]) is None)
    assert_true(pairs([], [z]) is None)
  }
}

///|
test "batch sorts a copy, excludes secondaries and groups by float and direction" {
  let a = fixture(1, 0, -1)
  let b = fixture(2, 0, -1)
  let c = fixture(3, 0, -1)
  let input = [
    c,
    { ..a, primary: false, },
    { ..b, direction: "D", },
    a,
    { ..b, wmo: "7654321", },
    b,
  ]
  let comparisons = pairs(input, []).unwrap()
  assert_eq(input[0].cycle, 3)
  assert_eq(comparisons.map(x => (x.earlier.cycle, x.later.cycle)), [
    (1, 2),
    (1, 3),
    (2, 3),
  ])
  for x in comparisons {
    assert_true(x.depths.is_empty())
    assert_eq(x.separation_km, 0.0)
    assert_eq(x.heat_delta_j_m2, Some(0.0))
    assert_eq(x.mld_delta_m, Some(0.0))
  }
  assert_true(pairs([a], []).unwrap().is_empty())
}
