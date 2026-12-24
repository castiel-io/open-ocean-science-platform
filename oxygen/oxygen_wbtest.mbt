///|
test "reference points for potential temperature and Practical Salinity" {
  // Independent evaluations with GSW-C gsw_o2sol_sp_pt.
  for
    (sp, pt, expected) in [
      (35.0, 15.0, 247.778375331803),
      (35, 0, 347.90287113148526),
      (35, 25, 206.7667910395476),
      (0, 0, 457.0057297135252),
      (0, 25, 258.9676282464411),
      (40, -2, 352.56195978136424),
      (0, 40, 201.93155415629306),
    ] {
    assert_true((solubility(sp, pt).unwrap() - expected).abs() < 1.0e-10)
  }
}

///|
test "air equilibrium and excess oxygen preserve the sign of AOU" {
  let equilibrium = solubility(35, 15).unwrap()
  let balance = diagnose(35, 15, 1025, MicromolesPerKg(equilibrium)).unwrap()
  assert_true(
    balance.aou_umol_kg == 0 && (balance.saturation_pct - 100).abs() < 1.0e-12,
  )
  let excess = diagnose(35, 15, 1025, MicromolesPerKg(1.5 * equilibrium)).unwrap()
  assert_true(
    excess.aou_umol_kg < 0 && (excess.saturation_pct - 150).abs() < 1.0e-12,
  )
  let empty = diagnose(35, 15, 1025, MilligramsPerLitre(0)).unwrap()
  assert_true(
    empty.hypoxic &&
    empty.saturation_pct == 0 &&
    empty.aou_umol_kg == equilibrium,
  )
}

///|
test "mass and volume observations agree after density conversion" {
  let a = diagnose(35, 15, 1025, MicromolesPerKg(50)).unwrap()
  let b = diagnose(35, 15, 1025, MilligramsPerLitre(1.6399385)).unwrap()
  assert_true((a.oxygen_mg_l - 1.6399385).abs() < 1.0e-12)
  assert_true((b.oxygen_umol_kg - 50).abs() < 1.0e-12)
  assert_true((a.saturation_pct - b.saturation_pct).abs() < 1.0e-12)
  assert_true(a.hypoxic && b.hypoxic)
  let fresh = diagnose(35, 15, 1000, MicromolesPerKg(62)).unwrap()
  let dense = diagnose(35, 15, 1030, MicromolesPerKg(62)).unwrap()
  assert_true(fresh.hypoxic && !dense.hypoxic)
  assert_true(fresh.saturation_pct == dense.saturation_pct)
}

///|
test "threshold is strict, configurable and expressed in mg per litre" {
  for x in [1.99, 2.0, 2.01] {
    let sample = MilligramsPerLitre(x)
    assert_true(diagnose(35, 10, 1025, sample).unwrap().hypoxic == (x < 2))
    assert_true(
      diagnose(35, 10, 1025, sample, threshold_mg_l=3).unwrap().hypoxic,
    )
  }
}

///|
test "level uses surface potential temperature and in-situ density" {
  let z = at_level(35, 35.16504, 6, 1200, MilligramsPerLitre(1.8)).unwrap()
  assert_true((z.pt0_c - 5.88808457417661).abs() < 1.0e-10)
  assert_true((z.density_kg_m3 - 1033.0152750062614).abs() < 1.0e-9)
  assert_true((z.equilibrium_umol_kg - 301.023400287064).abs() < 1.0e-9)
  assert_true(z.hypoxic && z.oxygen_mg_l == 1.8)
}

///|
test "reject nonfinite, out of bounds and missing oxygen sentinels" {
  let sample = MicromolesPerKg(50)
  for x in [-1.0, 1.0 / 0.0, 0.0 / 0.0, 99999.0] {
    assert_true(solubility(x, 15) is None)
    assert_true(diagnose(35, 15, x, sample) is None)
    assert_true(diagnose(35, 15, 1025, MicromolesPerKg(x)) is None)
    assert_true(diagnose(35, 15, 1025, MilligramsPerLitre(x)) is None)
    assert_true(diagnose(35, 15, 1025, sample, threshold_mg_l=x) is None)
    assert_true(at_level(35, 35.16, 15, x, sample) is None)
  }
  assert_true(solubility(35, -2.1) is None)
  assert_true(solubility(35, 40.1) is None)
  assert_true(at_level(35, 43, 15, 0, sample) is None)
}
