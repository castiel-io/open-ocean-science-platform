///|
fn cast_fixture(cycle : Int32, cold : Bool, gap : Bool) -> @changes.Cast {
  let parcels : Array[@seawater.Parcel] = []
  for i, p in [0.0, 40.0, 80.0, 120.0, 160.0] {
    if i == 3 && gap {
      continue
    }
    parcels.push({
      level: i,
      p_dbar: p,
      sa_g_kg: 35,
      ct_c: (if cold { 12.0 } else { 15.0 }) - p / 25,
    })
  }
  {
    wmo: "12345",
    cycle,
    profile: 0,
    direction: "A",
    primary: true,
    time_qc: 1,
    lon: 10,
    lat: 35,
    section: @seawater.Section::new(parcels, 35).unwrap(),
  }
}

///|
test "heat interval, reference depth and threshold vary independently" {
  let first = cast_fixture(1, false, false)
  let section = first.section
  let w = parse_window("10,100,10,0.03")
  let a = budget(section, w).unwrap()
  let b = budget(section, { ..w, bottom_m: 50, }).unwrap()
  let c = budget(section, { ..w, reference_m: 30, }).unwrap()
  let d = budget(section, { ..w, threshold_kg_m3: 0.2, }).unwrap()
  assert_true(a.heat_j_m2.unwrap() > b.heat_j_m2.unwrap())
  assert_eq(a.heat_j_m2, c.heat_j_m2)
  assert_eq(a.mld_m, b.mld_m)
  assert_true(a.mld_m.unwrap() < c.mld_m.unwrap())
  assert_true(a.mld_m.unwrap() < d.mld_m.unwrap())
  let base = budget(section, parse_window("")).unwrap()
  assert_eq((base.mld_m, base.heat_j_m2), first.diagnostics())
}

///|
test "heat gaps are not bridged and do not erase a shallower density crossing" {
  let a = cast_fixture(1, false, false)
  let b = cast_fixture(3, true, true)
  let w = parse_window("10,110,10,0.03")
  let r = budget(b.section, w).unwrap()
  assert_true(r.heat_j_m2 is None && r.mld_m is Some(_))
  let rows = budgets([b, a], w)
  assert_true(
    rows[2]
    is {
      "kind": String("budget_change"),
      "first": Number(1, ..),
      "last": Number(3, ..),
      "heat_delta_j_m2": Null,
      "mld_delta_m": Number(_, ..),
      ..
    },
  )
  let restricted = { ..w, bottom_m: 70, reference_m: 90, }
  let r = budget(b.section, restricted).unwrap()
  assert_true(r.heat_j_m2 is Some(_) && r.mld_m is None)
}

///|
test "cycle differences are signed and skip secondary or unrelated casts" {
  let a = cast_fixture(1, false, false)
  let b = cast_fixture(2, true, false)
  let w = parse_window("10,110,10,0.03")
  let rows = budgets(
    [
      b,
      a,
      { ..b, primary: false, },
      { ..a, wmo: "67890", },
      { ..b, direction: "D", },
    ],
    w,
  )
  assert_eq(rows.length(), 6)
  guard rows[5] is { "heat_delta_j_m2": Number(change, ..), .. } else {
    fail("missing heat change")
  }
  let old = budget(a.section, w).unwrap().heat_j_m2.unwrap()
  let current = budget(b.section, w).unwrap().heat_j_m2.unwrap()
  assert_true(change < 0 && change == current - old)
  assert_true((Some(budgets([a, a], w)) catch { _ => None }) is None)
}

///|
test "invalid depths, density increments and malformed lists are rejected" {
  for
    text in [
      "1,2,3", "10,10,10,0.03", "-1,50,10,0.03", "10,700,10,0", "10,700,10,-1", "10,700,10,inf",
      "0,1,2,NaN", "0,1,2,0.1,4", "0,2,1,", "0,2,12000,0.1",
    ] {
    assert_true((Some(parse_window(text)) catch { _ => None }) is None)
  }
}
