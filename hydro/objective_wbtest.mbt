///|
test "symmetric observations match the closed form posterior with observation noise" {
  let cfg = grid_plan("ct,3,2,1,100,200", "179,34,-179,36,3,3", 1)
  let covariance = [[1.0, 0.5], [0.5, 1.0]]
  let (x, u) = objective_estimate(cfg, covariance, [0, 1], [2, 4], [0.75, 0.75]).unwrap()
  assert_true((x - (3.0 + 6.0 * 0.75 / 1.75)).abs() < 1.0e-12)
  assert_true((u - 2.0 * (1.0 - 2 * 0.75 * 0.75 / 1.75).sqrt()).abs() < 1.0e-12)
  let (x2, u2) = objective_estimate(
    { ..cfg, noise: 4, },
    covariance,
    [0, 1],
    [2, 4],
    [0.75, 0.75],
  ).unwrap()
  assert_true(x2 < x && u2 > u && u2 < 2)
}

///|
test "the middle column crosses the dateline and missing depth samples stay masked" {
  let a = mock_profile("12345", 179.5, 35)
  let b = mock_profile("23456", -179.5, 35)
  let depths = [0.0, 100.0]
  let sites = transect(
    [a, b],
    [Some(site_cast(a)), Some(site_cast(b, cold=true, gap=true))],
    depths,
    2,
  )
  let cfg = grid_plan("ct,13.5,2,0.1,100,110", "179,34,-179,36,3,3", 2)
  guard objective_rows(sites, depths, cfg)
    is [{ "cells": Array(top), .. }, { "cells": Array(bottom), .. }] else {
    fail("layers")
  }
  guard top[4]
    is {
      "lon": Number(180, ..),
      "lat": Number(35, ..),
      "status": String("ok"),
      "value": Number(v, ..),
      ..
    } else {
    fail("date line")
  }
  assert_true((v - 13.5).abs() < 1.0e-11)
  assert_true(
    top[0] is { "status": String("sparse"), "posterior_sd": Null, .. },
  )
  assert_true(top[5] is { "lon": Number(-179, ..), .. })
  assert_true(
    bottom[4]
    is {
      "stations": Array([Number(0, ..)]),
      "value": Null,
      "posterior_sd": Null,
      ..
    },
  )
}

///|
test "duplicate locations, repeated floats, estimated time and asynchronous stations fail locally" {
  let a = mock_profile("12345", 1, 35)
  let b = mock_profile("23456", 2, 35)
  for
    q in [
      { ..b, lon: a.lon, },
      { ..b, wmo: a.wmo, },
      { ..b, time_qc: 8, },
      { ..b, juld: a.juld + 1.5, },
    ] {
    let sites = transect(
      [a, q],
      [Some(site_cast(a)), Some(site_cast(q))],
      [10],
      2,
    )
    let cfg = grid_plan("sa,35,0.1,0.01,100,200", "1,35,2,36,2,2", 1)
    guard objective_rows(sites, [10], cfg) is [{ "cells": Array(cells), .. }] else {
      fail("grid")
    }
    for x in cells {
      assert_true(x is { "value": Null, "posterior_sd": Null, .. })
    }
  }
}

///|
test "a positive covariance model and a bounded increasing grid are required" {
  let good = "sigma0,25,1,0.1,100,150"
  for
    bad in [
      "ct,0,1,0,100,100", "sa,0,0,1,100,100", "ct,NaN,1,1,100,100", "ct,0,1,1,20,150",
      "foo,0,1,2,100,150",
    ] {
    assert_true(
      (Some(grid_plan(bad, "0,0,1,1,2,2", 1)) catch { _ => None }) is None,
    )
  }
  for
    raw in [
      "0,0,1,1,3.5,2", "0,0,0,1,2,2", "0,1,1,0,2,2", "0,0,1,1,64,64", "0,0,1,1,1,2",
    ] {
    assert_true((Some(grid_plan(good, raw, 2)) catch { _ => None }) is None)
  }
}
