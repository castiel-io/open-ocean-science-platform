///|
fn site_cast(
  p : @argo.Profile,
  gap~ : Bool = false,
  cold~ : Bool = false,
) -> @changes.Cast {
  let cast = cast_fixture(p.cycle, cold, gap)
  { ..cast, wmo: p.wmo, lon: p.lon, lat: p.lat, time_qc: p.time_qc, }
}

///|
test "stations keep file order, short dateline legs and signed sampling time offsets" {
  let a = mock_profile("12345", 179.5, 35)
  let b = { ..mock_profile("23456", -179.5, 35), juld: 24999.5, }
  let c = { ..mock_profile("34567", -178.5, 35), juld: 25000.5, }
  let secondary = { ..a, index: 1, scheme: "Secondary sampling", }
  let grid = section_depths("0,10,50,100,300")
  let sites = transect(
    [a, secondary, b, c],
    [Some(site_cast(a)), None, Some(site_cast(b, gap=true)), Some(site_cast(c))],
    grid,
    3,
  )
  assert_eq(sites.map(x => x.link), ["start", "local", "local"])
  assert_eq(sites.map(x => x.offset_h), [None, Some(-12.0), Some(24.0)])
  assert_true(sites[0].leg_km is None && sites[0].distance_km == 0)
  assert_true(sites[1].distance_km > 90 && sites[1].distance_km < 92)
  assert_eq(
    sites[2].distance_km,
    sites[1].distance_km + sites[2].leg_km.unwrap(),
  )
  assert_true(sites[1].cells[0] is Some(Sample(0, _)))
  assert_true(sites[1].cells[1] is Some(Linear(0, 1, _)))
  assert_true(sites[1].cells[3] is Some(Gap))
  assert_true(sites[1].cells[4] is Some(Outside))
  guard section_row(sites[1], 1, grid)
    is { "station": Number(1, ..), "levels": Array(levels), .. } else {
    fail("station")
  }
  assert_true(
    levels[1]
    is {
      "source_levels": Array([Number(0, ..), Number(1, ..)]),
      "ct_c": Number(_, ..),
      ..
    },
  )
  assert_true(
    levels[3] is { "method": String("gap"), "ct_c": Null, "sa_g_kg": Null, .. },
  )
}

///|
test "empty columns remain in place and invalid primary metadata rejects a section" {
  let a = mock_profile("12345", 45, 35)
  let b = {
    ..mock_profile("23456", 46, 35),
    status: "no_eligible_data",
    levels: [],
  }
  let c = mock_profile("34567", 47, 35)
  let stations = transect(
    [a, b, c],
    [Some(site_cast(a)), None, Some(site_cast(c))],
    [10],
    3,
  )
  assert_eq(stations.length(), 3)
  assert_true(
    section_cell(10, stations[1].cells[0])
    is { "method": String("no_data"), "rho_kg_m3": Null, .. },
  )
  assert_true(stations[2].leg_km.unwrap() < 100)
  for
    bad in [
      { ..b, status: "excluded_mode", },
      { ..b, status: "excluded_location_time", },
      { ..b, scheme: "Secondary sampling", },
      { ..b, index: 1, },
    ] {
    assert_true(
      (Some(transect([a, bad], [Some(site_cast(a)), None], [10], 2)) catch {
        _ => None
      })
      is None,
    )
  }
  assert_true(
    (Some(transect([a], [Some(site_cast(a))], [10], 1)) catch { _ => None })
    is None,
  )
}

///|
test "cross-station context distinguishes distance, clock, repetition and estimates" {
  let a = mock_profile("12345", 0, 0)
  let b = mock_profile("23456", 1, 0)
  assert_eq(link_status(a, b, 1), "local")
  assert_eq(link_status(a, b, 500), "local")
  assert_eq(link_status(a, b, 0.999), "distance")
  assert_eq(link_status(a, b, 500.01), "distance")
  assert_eq(link_status(a, { ..b, time_qc: 8, }, 90), "estimated_time")
  assert_eq(link_status(a, { ..a, cycle: 2, }, 90), "same_float")
  assert_eq(
    link_status(a, { ..b, juld: a.juld - 1.01, }, 90),
    "time_separation",
  )
}

///|
test "a vertical section requires strictly increasing finite physical depths" {
  assert_eq(section_depths("0,10.5,12000"), [0.0, 10.5, 12000.0])
  for
    text in [
      "",
      "-1,5",
      "NaN",
      "2,1",
      "2,2",
      "1,2,",
      "1,inf",
      "12001",
      Array::makei(65, i => i.to_string()).join(","),
    ] {
    assert_true((Some(section_depths(text)) catch { _ => None }) is None)
  }
}

///|
fn study_cast(
  id : String,
  lon : Double,
  temperature : Double,
  omit~ : Int32 = -1,
) -> (@argo.Profile, @changes.Cast) {
  let base = mock_profile(id, lon, 35)
  let levels = []
  let parcels : Array[@seawater.Parcel] = []
  for i in 0..<16 {
    if i == omit {
      continue
    }
    let p = i.to_double() * 50
    levels.push({ ..base.levels[0], index: i, p_dbar: p, })
    parcels.push({ level: i, p_dbar: p, sa_g_kg: 35, ct_c: temperature, })
  }
  let profile = { ..base, slots: 16, levels, }
  let section = @seawater.Section::new(parcels, profile.lat).unwrap()
  (profile, { ..site_cast(profile), section, })
}

///|
test "joint diagnostics retain primary order and independent pressure and depth grids" {
  let (a, x) = study_cast("12345", 1, 12)
  let (b, y) = study_cast("23456", 2, 13)
  let (c, z) = study_cast("34567", 3, 15)
  let rows = [a, { ..a, index: 1, scheme: "Secondary sampling", }, b, c]
  let casts = [Some(x), None, Some(y), Some(z)]
  let depths = [15.0, 215.0]
  let sites = transect(rows, casts, depths, 3)
  let out = transect_diagnostics(rows, casts, sites, depths)
  assert_eq(out.length(), 8)
  let expected = transport_rows(rows, casts, 3, 700, [10, 50, 100, 300, 700])
  expected.append(front_rows(sites, depths, criterion("ct,0.005")))
  assert_eq(out, expected)
  guard out[0]
    is { "status": String("complete"), "left_relative_sv": Number(v, ..), .. } else {
    fail("complete transport")
  }
  assert_true(v > 0)
  assert_true(out[3] is { "candidates": Number(4, ..), .. })
  let reverse = [c, b, a]
  let reversed = [Some(z), Some(y), Some(x)]
  let back = transect_diagnostics(
    reverse,
    reversed,
    transect(reverse, reversed, depths, 3),
    depths,
  )
  guard back[0] is { "left_relative_sv": Number(w, ..), .. } else {
    fail("reverse transport")
  }
  assert_true((v + w).abs() < 1.0e-12)
}

///|
test "joint diagnostics neither bridge a missing index nor drop an empty station" {
  let (a, x) = study_cast("12345", 1, 12)
  let (b, y) = study_cast("23456", 2, 13, omit=4)
  let empty = {
    ..mock_profile("34567", 3, 35),
    status: "no_eligible_data",
    levels: [],
  }
  let (c, z) = study_cast("45678", 4, 15)
  let rows = [a, b, empty, c]
  let casts = [Some(x), Some(y), None, Some(z)]
  let depths = [10.0, 200.0, 400.0]
  let sites = transect(rows, casts, depths, 4)
  let out = transect_diagnostics(rows, casts, sites, depths)
  assert_true(
    out[0] is { "status": String("incomplete"), "left_relative_sv": Null, .. },
  )
  assert_true(
    out[1]
    is { "status": String("coverage"), "eligible_layers": Number(1, ..), .. },
  )
  for i in [2, 3] {
    assert_true(out[i] is { "status": String("no_data"), .. })
  }
  assert_true(
    out[4] is { "eligible": Number(2, ..), "unavailable": Number(7, ..), .. },
  )
  assert_true(out[6] is { "ct_c_per_km": Null, "candidate": Null, .. })
}
