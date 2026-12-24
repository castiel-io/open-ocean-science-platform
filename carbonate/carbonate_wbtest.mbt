///|
test "rounded check values from Guide to Best Practices chapter 5" {
  let k = constants(35, 25)
  assert_true((@math.ln(k.k0) + 3.5617).abs() < 0.0001)
  assert_true((@math.log10(k.k1) + 5.8472).abs() < 0.0001)
  assert_true((@math.log10(k.k2) + 8.9660).abs() < 0.0001)
  assert_true((@math.ln(k.kb) + 19.7964).abs() < 0.0001)
  assert_true((@math.ln(k.kf) + 6.09).abs() < 0.01)
  assert_true((@math.ln(k.kw) + 30.434).abs() < 0.001)
}

///|
test "synthetic surface reference solved independently by Newton iteration" {
  let s = equilibrate(35, 25, 2300, 2000).unwrap()
  assert_true((s.ph_total - 8.045791499569095).abs() < 1.0e-11)
  assert_true((s.co2_star_umol_kg - 11.23713879788541).abs() < 1.0e-9)
  assert_true((s.bicarbonate_umol_kg - 1775.3923701968813).abs() < 1.0e-9)
  assert_true((s.carbonate_umol_kg - 213.37049100523328).abs() < 1.0e-9)
  assert_true((s.fco2_uatm - 395.7870378389646).abs() < 1.0e-9)
  assert_true((s.pco2_uatm - 397.0534634070076).abs() < 1.0e-9)
  assert_true((s.omega_aragonite - 3.3847062232917176).abs() < 1.0e-10)
}

///|
test "carbon mass, dissociation ratios and total alkalinity close over the grid" {
  for sp in [20.0, 28.0, 35.0, 40.0] {
    for t in [9.0, 15.0, 25.0, 33.0] {
      let k = constants(sp, t)
      for b in [1600.0, 2000.0, 2400.0] {
        let s = equilibrate(sp, t, b + 200, b).unwrap()
        let a = s.bicarbonate_umol_kg
        let z = s.carbonate_umol_kg
        assert_true((s.co2_star_umol_kg + a + z - b).abs() < 1.0e-9)
        let h = @math.pow(10, -s.ph_total)
        assert_true((h * a / s.co2_star_umol_kg / k.k1 - 1).abs() < 1.0e-10)
        assert_true((h * z / a / k.k2 - 1).abs() < 1.0e-10)
        assert_true(s.alkalinity_residual_umol_kg.abs() < 1.0e-9)
        assert_true(s.fco2_uatm > 0 && s.fco2_uatm < s.pco2_uatm)
      }
    }
  }
}

///|
test "adding CO2 lowers pH and can cross aragonite saturation" {
  let x = add_carbon(35, 25, 2300, 2000, 300).unwrap()
  assert_true(x.before.omega_aragonite > 1 && x.after.omega_aragonite < 1)
  assert_true(x.delta_omega_aragonite < 0 && x.delta_carbonate_umol_kg < 0)
  assert_true(
    x.delta_pco2_uatm > 0 && x.delta_ph < 0 && x.hydrogen_change_pct > 0,
  )
  assert_true((x.after.ph_total - 7.326156708382259).abs() < 1.0e-11)
  assert_true((x.hydrogen_change_pct - 424.3663223752).abs() < 1.0e-8)
  assert_true(x.after.dic_umol_kg == x.before.dic_umol_kg + 300)
}

///|
test "adding no carbon gives no change" {
  let x = add_carbon(35, 15, 2300, 2000, 0).unwrap()
  assert_true(x.delta_ph == 0 && x.delta_pco2_uatm == 0)
  assert_true(x.delta_carbonate_umol_kg == 0 && x.delta_omega_aragonite == 0)
  assert_true(x.hydrogen_change_pct == 0)
}

///|
test "reject extrapolation, an unsupported root or invalid second state" {
  for bad in [-1.0, 0.0 / 0.0, 1.0 / 0.0, 99999.0] {
    assert_true(equilibrate(bad, 25, 2300, 2000) is None)
    assert_true(equilibrate(35, bad, 2300, 2000) is None)
    assert_true(equilibrate(35, 25, bad, 2000) is None)
    assert_true(equilibrate(35, 25, 2300, bad) is None)
    assert_true(add_carbon(35, 25, 2300, 2000, bad) is None)
  }
  assert_true(equilibrate(19, 25, 2300, 2000) is None)
  assert_true(equilibrate(35, 8, 2300, 2000) is None)
  assert_true(equilibrate(35, 25, 600, 2000) is None)
  assert_true(equilibrate(35, 25, 2300, 1000) is None)
  assert_true(add_carbon(35, 25, 2300, 2000, 500) is None)
  assert_true(add_carbon(35, 25, 2300, 2000, 501) is None)
}
