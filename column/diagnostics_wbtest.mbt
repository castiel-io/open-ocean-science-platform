///|
fn point(
  i : Int32,
  z : Double,
  sigma : Double,
  ct : Double,
  rho : Double,
) -> Sample {
  { level: i, depth_m: z, sigma0_kg_m3: sigma, ct_c: ct, rho_kg_m3: rho, }
}

///|
fn layer(i : Int32, z : Double, sigma : Double) -> Sample {
  point(i, z, sigma, 2.0, 1025.0)
}

///|
test "interpolate reference and first crossing within the same segment" {
  let ps = [layer(0, 0, 24.0), layer(1, 20, 24.125)]
  assert_eq(mixed_layer_depth(ps, 10, 0.03125), Some(15.0))
  assert_eq(mixed_layer_depth(ps, 10, 0.0625), Some(20.0))
  assert_true(mixed_layer_depth(ps, 10, 0.07) is None)
}

///|
test "first threshold after a density inversion is retained before a gap" {
  let ps = [
    layer(0, 5, 25.0),
    layer(1, 15, 25.0),
    layer(2, 25, 24.875),
    layer(3, 35, 25.125),
    layer(5, 50, 26.0),
  ]
  assert_eq(mixed_layer_depth(ps, 10, 0.0625), Some(32.5))
  assert_true(mixed_layer_depth(ps, 10, 0.25) is None)
  assert_true(heat_content(ps, 10, 45) is None)
}

///|
test "the default density threshold can fall between two sampled levels" {
  let ps = [
    layer(0, 10, 25.0),
    layer(1, 30, 25.10),
    layer(2, 50, 24.80),
    layer(3, 60, 26.0),
  ]
  guard mixed_layer_depth(ps, 10, 0.03) is Some(z) else {
    fail("missing crossing")
  }
  assert_true((z - 16.0).abs() < 1.0e-10)
}

///|
test "do not interpolate over a rejected layer at the reference depth" {
  let ps = [layer(0, 5, 23.0), layer(2, 15, 24.0), layer(3, 25, 25.0)]
  assert_true(mixed_layer_depth(ps, 10, 0.03) is None)
  assert_true(heat_content(ps, 10, 20) is None)
  assert_eq(mixed_layer_depth(ps, 15, 0.5), Some(20.0))
  assert_true(heat_content(ps, 15, 25) is Some(_))
}

///|
test "100 metres is inclusive, a wider interval is a break even if clipped" {
  let ps = [layer(1, 10, 25.0), layer(2, 110, 26.0), layer(3, 210.001, 27.0)]
  assert_eq(mixed_layer_depth(ps, 10, 0.5), Some(60.0))
  assert_true(mixed_layer_depth(ps, 110, 0.5) is None)
  assert_true(heat_content(ps, 10, 110) is Some(_))
  assert_true(heat_content(ps, 110, 111) is None)
}

///|
test "no threshold in a uniform profile, negative heat is retained" {
  let ps = [point(0, 0, 25, -1, 1030), point(1, 40, 25, -1, 1030)]
  assert_true(mixed_layer_depth(ps, 10, 0.03) is None)
  guard heat_content(ps, 10, 35) is Some(h) else { fail("incomplete") }
  assert_true((h + 25.0 * 1030.0 * 3991.86795711963).abs() < 1.0e-6)
}

///|
test "clip the product of density and temperature, including both boundaries" {
  let ps = [point(0, 0, 25, 0, 1000), point(1, 100, 26, 10, 1050)]
  // rho * CT goes linearly from 0 to 10500. Its average over 10..70 is 4200.
  guard heat_content(ps, 10, 70) is Some(h) else { fail("no coverage") }
  assert_true((h - 60.0 * 4200.0 * 3991.86795711963).abs() < 1.0e-6)
}

///|
test "piecewise integral on multiple nonuniform intervals" {
  let ps = [
    point(0, 0, 25, 1, 1000),
    point(1, 20, 26, 5, 1000),
    point(2, 80, 27, -1, 1000),
  ]
  guard heat_content(ps, 10, 70) is Some(h) else { fail("no coverage") }
  // 10..20 at mean 4 °C, then 20..70 at mean 2.5 °C.
  assert_true((h - 165.0 * 1000.0 * 3991.86795711963).abs() < 1.0e-6)
}

///|
test "a thin uncovered slice still rules out extrapolation" {
  let ps = [layer(0, 10.00000001, 25), layer(1, 90, 26)]
  assert_true(heat_content(ps, 10, 90) is None)
  assert_true(heat_content(ps, 11, 90.00000001) is None)
  assert_true(mixed_layer_depth(ps, 10, 0.03) is None)
  assert_true(mixed_layer_depth(ps, 90, 0.03) is None)
}

///|
test "diagnostics depend only on the relevant physical properties" {
  let nan = 0.0 / 0.0
  let a = [point(0, 10, 25, nan, 99999), layer(1, 20, 26)]
  let b = [point(0, 10, nan, 5, 1025), layer(1, 20, 26)]
  assert_eq(mixed_layer_depth(a, 10, 0.5), Some(15.0))
  assert_true(heat_content(a, 10, 20) is None)
  assert_true(mixed_layer_depth(b, 10, 0.5) is None)
  assert_true(heat_content(b, 10, 20) is Some(_))
  for
    p in [
      point(0, 10, 25, 99999, 1025),
      point(0, 10, 25, 5, 99999),
      point(0, 10, 25, 5, 0),
    ] {
    assert_true(heat_content([p, layer(1, 20, 26)], 10, 20) is None)
  }
}

///|
test "empty, duplicate, out of order, negative and non-finite coordinates" {
  let a = layer(0, 10, 25)
  let b = layer(1, 20, 26)
  for
    ps in [
      [],
      [a],
      [b, a],
      [a, a],
      [a, layer(0, 20, 26)],
      [a, layer(1, 10, 26)],
      [a, layer(1, 0.0 / 0.0, 26)],
      [a, layer(1, 1.0 / 0.0, 26)],
      [layer(-1, 10, 25), b],
      [layer(0, -1, 25), b],
      [a, b, layer(2, 19, 26)],
    ] {
    assert_true(mixed_layer_depth(ps, 10, 0.03) is None)
    assert_true(heat_content(ps, 10, 20) is None)
  }
}

///|
test "invalid diagnostic parameters" {
  let ps = [layer(0, 10, 25), layer(1, 20, 26)]
  for value in [0.0, -1.0, 0.0 / 0.0, 1.0 / 0.0, 1.0e-30] {
    assert_true(mixed_layer_depth(ps, 10, value) is None)
    assert_true(mixed_layer_depth(ps, value, 0.03) is None)
    assert_true(heat_content(ps, 10, value) is None)
    assert_true(heat_content(ps, value, 20) is None)
  }
  assert_true(heat_content(ps, 15, 15) is None)
  assert_true(heat_content(ps, 15, 14) is None)
}
