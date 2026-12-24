///|
// Synthetic converted parcels. The summary reads only pressure and
// pressure error from the original levels, with CT and SA in the section.
fn series(
  points : Array[(Int32, Double, Double, Double)],
) -> (@argo.Profile, @changes.Cast) {
  let levels : Array[@argo.Level] = []
  let parcels : Array[@seawater.Parcel] = []
  for (index, p, t, s) in points {
    levels.push({
      index,
      p_dbar: p,
      t90_c: t,
      sp: s,
      p_error: 5,
      t_error: 0.001,
      sp_error: 0.01,
    })
    parcels.push({ level: index, p_dbar: p, ct_c: t, sa_g_kg: s, })
  }
  let p : @argo.Profile = {
    wmo: "1234567",
    cycle: 5,
    index: 1,
    mode: "D",
    direction: "A",
    scheme: "Secondary sampling",
    lat: 30,
    lon: 150,
    juld: 27000,
    position_qc: 1,
    time_qc: 8,
    slots: levels[levels.length() - 1].index + 1,
    status: "included",
    levels,
    rejected: [],
  }
  let c : @changes.Cast = {
    wmo: p.wmo,
    cycle: p.cycle,
    profile: p.index,
    direction: p.direction,
    primary: false,
    time_qc: p.time_qc,
    lon: p.lon,
    lat: p.lat,
    section: @seawater.Section::new(parcels, p.lat).unwrap(),
  }
  (p, c)
}

///|
test "secondary cast retains level numbers and complete pairs below the mixed layer" {
  let (p, c) = series([
    (4, 0, 22, 35),
    (5, 10, 22, 35),
    (6, 20, 15, 35),
    (7, 40, 14, 35.25),
    (8, 60, 10, 35.25),
  ])
  let s = summarize(p, c, 1, 12, 2).unwrap()
  assert_eq(s.minimum.level, 8)
  assert_true(s.minimum.depth_m > 12)
  assert_true(
    s.vertical is Some(v) && v.one_way_s > 0 && v.two_way_s == 2 * v.one_way_s,
  )
  assert_true(s.heat_j_m2 is None)
  assert_true(s.mld_m is Some(z) && z > 10 && z < 19)
  assert_eq(s.all.intervals, 4)
  assert_eq(s.all.pressure_overlap, 2)
  let fast = s.all.steepest.unwrap()
  assert_eq((fast.top_level, fast.bottom_level), (5, 6))
  assert_true(fast.ct_c_per_m < 0 && fast.pressure_overlap)
  assert_eq(fast.mid_dbar, 15)
  assert_eq(fast.n2, fast.thermal + fast.haline)
  let deep = s.below_mld.unwrap()
  assert_eq(deep.intervals, 2)
  assert_eq(deep.steepest.unwrap().top_level, 7)
  assert_eq(deep.salinity_gradient.unwrap().top_level, 6)
  assert_true(
    deep.strongest.unwrap().n2 > 0 &&
    deep.density_gradient.unwrap().sigma0_kg_m3_per_m > 0,
  )
  let primary = summarize(
    { ..p, scheme: "Primary sampling", },
    { ..c, primary: true, },
    1,
    12,
    2,
  ).unwrap()
  assert_eq(primary.minimum.level, s.minimum.level)
}

///|
test "a skipped level blocks transit and rays but independent pairs survive" {
  let (p, c) = series([
    (0, 0, 18, 35),
    (1, 20, 17, 35),
    (3, 30, 3, 35),
    (4, 50, 5, 35),
  ])
  let s = summarize(p, c, 5, 40, 1).unwrap()
  assert_true(s.vertical is None)
  assert_eq(s.all.intervals, 2)
  assert_eq(s.all.negative, 1)
  assert_eq(s.all.strongest.unwrap().top_level, 0)
  assert_eq(s.all.steepest.unwrap().top_level, 3)
  assert_eq(s.minimum.level, 3)
  let pair = s.rays.unwrap()
  assert_true(pair.upper.stop is Gap)
  assert_true(pair.lower.stop is Turn)
  assert_true(pair.cycle is None)
  let end = @seawater.depth_m(20, p.lat).unwrap()
  assert_true(summarize(p, c, 5, end, 1).unwrap().vertical is Some(_))
  assert_true(summarize(p, c, 31, 45, 1).unwrap().vertical is Some(_))
}

///|
test "wide spacing blocks interpolation without suppressing later pairs" {
  let (p, c) = series([(3, 0, 18, 35), (4, 150, 2, 35), (5, 180, 6, 35)])
  let s = summarize(p, c, 10, 160, 1).unwrap()
  assert_true(s.vertical is None && s.mld_m is None && s.below_mld is None)
  assert_true(s.rays.unwrap().upper.stop is Gap)
  assert_eq(s.all.intervals, 1)
  assert_eq(s.all.negative, 1)
  assert_eq(s.all.steepest.unwrap().top_level, 4)
  assert_true(
    s.all.strongest is None &&
    s.all.salinity_gradient is None &&
    s.all.density_gradient is None,
  )
}

///|
test "no extrapolation or invented peaks for single or uniform samples" {
  let (p, c) = series([(7, 20, 12, 35)])
  let s = summarize(p, c, 1, 30, 10).unwrap()
  assert_eq(s.minimum.level, 7)
  assert_eq(s.all.intervals, 0)
  assert_true(
    s.all.steepest is None && s.all.strongest is None && s.vertical is None,
  )
  let (u, d) = series([(4, 0, 12, 35), (5, 50, 12, 35)])
  let same = summarize(u, d, 0, 12000, 0.1).unwrap()
  assert_eq(same.all.intervals, 1)
  assert_true(
    same.vertical is None &&
    same.all.steepest is None &&
    same.all.strongest is None,
  )
}

///|
test "ties favour the shallow pair and both ray turns are needed for a cycle" {
  let (p, c) = series([(0, 0, 15, 35), (1, 30, 4, 35), (2, 60, 14, 35)])
  let s = summarize(p, c, 2, 40, 2).unwrap()
  let ray = s.rays.unwrap()
  assert_true(ray.upper.stop is Turn && ray.lower.stop is Turn)
  assert_true(ray.cycle is Some(cycle) && cycle.time_s > 0)
  let earlier = s.all.steepest.unwrap()
  let later = {
    ..earlier,
    top_level: 5,
    bottom_level: 6,
    ct_c_per_m: -earlier.ct_c_per_m,
  }
  let peaks = empty_peaks().record_layer(earlier).record_layer(later)
  assert_eq(peaks.steepest.unwrap().top_level, earlier.top_level)
  assert_eq(peaks.strongest.unwrap().top_level, earlier.top_level)
}

///|
test "reject mismatched profiles, altered pressure, wrong indices and invalid settings" {
  let (p, c) = series([(0, 0, 18, 35), (1, 30, 10, 35)])
  let bad = 0.0 / 0.0
  for
    (top, bottom, angle) in [
      (-1.0, 20.0, 1.0),
      (0, 0, 1),
      (3, 2, 2),
      (0, 12001, 1),
      (0, 20, 0.09),
      (0, 20, 10.01),
      (bad, 20, 1),
      (1, bad, 1),
      (1, 20, bad),
      (1, 1.0 / 0.0, 1),
    ] {
    assert_true(summarize(p, c, top, bottom, angle) is None)
  }
  for
    q in [
      { ..p, index: 0, },
      { ..p, scheme: "Primary sampling", },
      { ..p, status: "excluded_mode", },
      { ..p, slots: 1, },
      { ..p, lat: 40, },
      { ..p, time_qc: 1, },
      { ..p, levels: [p.levels[0]], },
    ] {
    assert_true(summarize(q, c, 0, 20, 1) is None)
  }
  let b = p.levels[1]
  for r in [{ ..b, index: 2, }, { ..b, p_dbar: 31, }, { ..b, p_error: bad, }] {
    assert_true(
      summarize({ ..p, slots: 3, levels: [p.levels[0], r], }, c, 0, 20, 1)
      is None,
    )
  }
}
