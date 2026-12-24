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
