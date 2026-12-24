///|
test "signed gradients use individual leg lengths and inclusive absolute thresholds" {
  let a = mock_profile("12345", 0, 35)
  let b = mock_profile("23456", 1, 35)
  let c = mock_profile("34567", 2, 35)
  let grid = [10.0]
  let sites = transect(
    [a, b, c],
    [Some(site_cast(a)), Some(site_cast(b)), Some(site_cast(c))],
    grid,
    3,
  )
  let x : @seawater.Values = {
    ct_c: 10,
    sa_g_kg: 35,
    rho_kg_m3: 1024,
    sigma0_kg_m3: 24,
    speed_m_s: 1500,
  }
  let y : @seawater.Values = {
    ct_c: 6,
    sa_g_kg: 36,
    rho_kg_m3: 1027,
    sigma0_kg_m3: 26,
    speed_m_s: 1480,
  }
  let legs : Array[Site] = [
    { ..sites[0], cells: [Some(Sample(0, x))], },
    {
      ..sites[1],
      cells: [Some(Sample(0, y))],
      leg_km: Some(8),
      distance_km: 8,
    },
    {
      ..sites[2],
      cells: [Some(Sample(0, x))],
      leg_km: Some(8),
      distance_km: 16,
    },
  ]
  for text in ["ct,0.5", "sa,0.125", "rho,0.375", "sigma0,0.25"] {
    let rows = front_rows(legs, grid, criterion(text))
    assert_true(
      rows[0]
      is {
        "eligible": Number(2, ..),
        "candidates": Number(2, ..),
        "strongest": { "from_station": Number(0, ..), .. },
        ..
      },
    )
    assert_true(
      rows[1]
      is {
        "candidate": True,
        "ct_c_per_km": Number(-0.5, ..),
        "sa_g_kg_per_km": Number(0.125, ..),
        "rho_kg_m3_per_km": Number(0.375, ..),
        "sigma0_kg_m3_per_km": Number(0.25, ..),
        "speed_m_s_per_km": Number(-2.5, ..),
        ..
      },
    )
    assert_true(
      rows[2] is { "candidate": True, "ct_c_per_km": Number(0.5, ..), .. },
    )
  }
  let other = front_rows(legs, grid, criterion("sa,0.126"))
  assert_true(
    other[0]
    is {
      "candidates": Number(0, ..),
      "strongest": { "candidate": False, .. },
      ..
    },
  )
}

///|
test "no gradients across missing columns, gaps, or outside the measured profile" {
  let a = mock_profile("12345", 0, 35)
  let b = mock_profile("23456", 1, 35)
  let c = mock_profile("34567", 2, 35)
  let grid = [10.0, 100.0, 300.0]
  let left = Some(site_cast(a))
  let right = Some(site_cast(c))
  for mid in [None, Some(site_cast(b, gap=true))] {
    let sites = transect([a, b, c], [left, mid, right], grid, 3)
    let rows = front_rows(sites, grid, criterion("ct,0.05"))
    assert_eq(rows.length(), 7)
    for i in [2, 3, 5, 6] {
      assert_true(rows[i] is { "candidate": Null, "ct_c_per_km": Null, .. })
    }
    if mid is None {
      assert_true(
        rows[0] is { "unavailable": Number(6, ..), "strongest": Null, .. },
      )
    } else {
      assert_true(
        rows[0]
        is { "eligible": Number(2, ..), "candidates": Number(0, ..), .. },
      )
    }
  }
}

///|
test "coincident, repeated, distant or asynchronous casts cannot flag fronts" {
  let a = mock_profile("12345", 0, 35)
  let b = mock_profile("23456", 1, 35)
  for
    p in [
      { ..b, lon: 0, },
      { ..b, wmo: a.wmo, },
      { ..b, lon: 20, },
      { ..b, time_qc: 8, },
      { ..b, juld: a.juld + 1.1, },
    ] {
    let sites = transect(
      [a, p],
      [Some(site_cast(a)), Some(site_cast(p, cold=true))],
      [10],
      2,
    )
    let rows = front_rows(sites, [10], criterion("rho,0.000001"))
    assert_true(rows[0] is { "eligible": Number(0, ..), "strongest": Null, .. })
    assert_true(rows[1] is { "candidate": Null, "rho_kg_m3_per_km": Null, .. })
  }
}

///|
test "front criteria must name a supported scalar and finite positive limit" {
  for
    raw in [
      "", "salt,1", "ct", "ct,", "ct,0", "ct,-1", "ct,NaN", "rho,Infinity", "sigma0,1e999",
      "ct,1,2",
    ] {
    assert_true((Some(criterion(raw)) catch { _ => None }) is None)
  }
}
