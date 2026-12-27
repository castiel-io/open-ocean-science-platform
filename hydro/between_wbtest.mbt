///|
test "interior fractions use each adjacent pair, station errors and inherited gaps" {
  let a = mock_profile("12345", 179.5, 35)
  let b = mock_profile("23456", -179.5, 35)
  let c = mock_profile("34567", -178.5, 35)
  let depths = [0.0, 100.0, 300.0]
  let sites = transect(
    [a, b, c],
    [
      Some(site_cast(a)),
      Some(site_cast(b, cold=true, gap=true)),
      Some(site_cast(c)),
    ],
    depths,
    3,
  )
  let cfg = blend_settings("ct,100,0.25,0.5", "3,4,0", 3)
  let out = between_rows(sites, depths, cfg)
  assert_eq(out.length(), 4)
  guard out[0] is { "levels": Array(first), "distance_km": Number(d, ..), .. } else {
    fail("missing blend")
  }
  assert_eq(d, sites[1].distance_km * 0.25)
  assert_true(first[0] is { "value": Number(14.25, ..), .. })
  for k in [1, 2] {
    assert_true(
      first[k]
      is {
        "method": String("missing"),
        "standard_uncertainty": Null,
        "value": Null,
        ..
      },
    )
  }
  assert_true(
    out[1]
    is {
      "levels": Array(
        [
          {
            "value": Number(13.5, ..),
            "standard_uncertainty": Number(2.5, ..),
            ..
          },
          ..,
        ],
      ),
      ..
    },
  )
  assert_true(
    out[2]
    is {
      "levels": Array(
        [
          {
            "value": Number(12.75, ..),
            "standard_uncertainty": Number(3, ..),
            ..
          },
          ..,
        ],
      ),
      ..
    },
  )
}

///|
test "distance, time, repetition and empty columns cannot be bypassed" {
  let a = mock_profile("12345", 0, 35)
  let b = mock_profile("23456", 1, 35)
  for
    q in [
      b,
      { ..b, juld: a.juld + 2, },
      { ..b, time_qc: 8, },
      { ..b, wmo: a.wmo, },
    ] {
    let sites = transect(
      [a, q],
      [Some(site_cast(a)), Some(site_cast(q))],
      [10],
      2,
    )
    let r = between_rows(sites, [10], blend_settings("rho,50,0.5", "0,0", 2))
    assert_true(
      r[0]
      is {
        "levels": Array(
          [
            {
              "method": String("blocked"),
              "value": Null,
              "standard_uncertainty": Null,
              ..
            },
          ],
        ),
        ..
      },
    )
  }
  let c = mock_profile("34567", 2, 35)
  let sites = transect(
    [a, b, c],
    [Some(site_cast(a)), None, Some(site_cast(c))],
    [0],
    3,
  )
  for r in between_rows(sites, [0], blend_settings("speed,500,0.5", "1,1,1", 3)) {
    assert_true(
      r
      is {
        "levels": Array([{ "method": String("missing"), "value": Null, .. }]),
        ..
      },
    )
  }
}

///|
test "horizontal interpolation rejects extrapolation, ordering errors and unknown uncertainties" {
  for
    raw in [
      "", "salinity,10,0.2", "ct,10,0", "ct,10,1", "ct,10", "ct,501,0.1", "ct,10,0.9,0.8",
      "rho,10,NaN",
    ] {
    assert_true(
      (Some(blend_settings(raw, "1,2", 2)) catch { _ => None }) is None,
    )
  }
  for raw in ["", "2", "1,-1", "1,2,3", "1,NaN", "1,1e999"] {
    assert_true(
      (Some(blend_settings("sigma0,10,0.5", raw, 2)) catch { _ => None })
      is None,
    )
  }
}
