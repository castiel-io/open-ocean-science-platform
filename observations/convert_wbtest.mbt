///|
fn observation() -> @argo.Profile {
  let levels : Array[@argo.Level] = []
  for i in [0, 1, 3, 4] {
    let v = i.to_double()
    levels.push({
      index: i,
      p_dbar: 20 * v,
      t90_c: 18 - v,
      sp: 34 + v / 10,
      p_error: 0.5,
      t_error: 0.001,
      sp_error: 0.01,
    })
  }
  {
    wmo: "1234567",
    cycle: 7,
    index: 1,
    mode: "D",
    direction: "A",
    scheme: "Primary sampling",
    lat: -20,
    lon: 110,
    juld: 25000,
    position_qc: 1,
    time_qc: 8,
    slots: 5,
    status: "included",
    levels,
    rejected: [{ index: 2, reason: "qc", }],
  }
}

///|
fn regional(sp : Double, p : Double, x : Double, y : Double) -> Double? {
  guard x == 110 && y == -20 else { return None }
  @salinity.absolute(sp, p / 1000000.0)
}

///|
test "screened inputs retain metadata and original holes in depth" {
  let a = observation()
  let cast = build_cast(a, regional).unwrap()
  assert_eq(cast.time_qc, 8)
  assert_eq(cast.profile, 1)
  assert_true(cast.primary)
  let rows = cast.section.readings().to_array()
  assert_eq(rows.map(r => r.level), [0, 1, 3, 4])
  assert_true(cast.section.at_depth(35) is Some(Gap))
  let (mld, heat) = cast.diagnostics()
  assert_true(mld is Some(_))
  assert_true(heat is None)
  for i, r in rows {
    let src = a.levels[i]
    let sa = regional(src.sp, src.p_dbar, 110, -20).unwrap()
    assert_eq(sa, r.values.sa_g_kg)
    assert_eq(
      @seawater.conservative_temperature(sa, src.t90_c, src.p_dbar),
      Some(r.values.ct_c),
    )
    assert_eq(@seawater.depth_m(src.p_dbar, -20), Some(r.depth_m))
  }
}

///|
test "unavailable salinity and excluded profiles never yield partial casts" {
  let a = observation()
  assert_true(
    build_cast(a, fn(sp, p, x, y) {
      if p == 60 {
        None
      } else {
        regional(sp, p, x, y)
      }
    })
    is None,
  )
  for
    bad in [
      { ..a, mode: "R", },
      { ..a, status: "excluded_mode", },
      { ..a, time_qc: 4, },
      { ..a, position_qc: 8, },
      { ..a, slots: 3, },
      { ..a, levels: [], },
    ] {
    assert_true(build_cast(bad, regional) is None)
  }
}

///|
test "primary selection uses sampling scheme even when profiles are reordered" {
  let a = observation()
  let b = { ..a, cycle: 9, }
  let extra = build_cast(
    { ..b, index: 0, scheme: "Secondary sampling", },
    regional,
  ).unwrap()
  let pair = @changes.pairs(
    [extra, build_cast(b, regional).unwrap(), build_cast(a, regional).unwrap()],
    [10, 35],
  ).unwrap()
  assert_eq(pair.length(), 1)
  assert_eq(pair[0].earlier.cycle, 7)
  assert_eq(pair[0].later.profile, 1)
  assert_eq(pair[0].depths[0].delta.unwrap().ct_c, 0.0)
  assert_true(pair[0].depths[1].delta is None)
}
