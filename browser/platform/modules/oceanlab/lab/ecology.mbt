///|
fn equilibrium_row(s : @carbonate.Equilibrium) -> Array[Double] {
  [
    s.dic_umol_kg, s.ph_total, s.co2_star_umol_kg, s.bicarbonate_umol_kg,
    s.carbonate_umol_kg, s.fco2_uatm, s.pco2_uatm, s.omega_aragonite,
    s.alkalinity_residual_umol_kg,
  ]
}

///|
#export_name("carbon")
pub fn carbon(
  dic : Double, alk : Double, add : Double, temp : Double, salinity : Double,
) -> FixedArray[FixedArray[Double]] {
  write_rows(carbon_rows(dic, alk, add, temp, salinity))
}

///|
fn carbon_rows(
  dic : Double, alk : Double, add : Double, temp : Double, salinity : Double,
) -> Array[Array[Double]] {
  guard @carbonate.add_carbon(salinity, temp, alk, dic, add) is Some(change) else {
    return []
  }
  let rows : Array[Array[Double]] = [[
    change.after.ph_total, change.delta_ph, change.after.pco2_uatm,
    change.after.omega_aragonite, change.hydrogen_change_pct,
    change.delta_pco2_uatm, change.delta_carbonate_umol_kg, change.delta_omega_aragonite,
  ], equilibrium_row(change.before), equilibrium_row(change.after)]
  for i in 0..<61 {
    let delta = i.to_double() * 2
    guard @carbonate.equilibrate(salinity, temp, alk, dic + delta) is Some(e) else {
      break
    }
    rows.push([delta, e.ph_total, e.pco2_uatm, e.omega_aragonite])
  }
  rows
}

///|
#export_name("o2")
pub fn o2(
  oxygen : Double, temp : Double, salinity : Double, threshold : Double,
) -> FixedArray[FixedArray[Double]] {
  write_rows(o2_rows(oxygen, temp, salinity, threshold))
}

///|
fn o2_rows(
  oxygen : Double, temp : Double, salinity : Double, threshold : Double,
) -> Array[Array[Double]] {
  let sample = @oxygen.diagnose(
    salinity, temp, 1025, @oxygen.MilligramsPerLitre(oxygen), threshold_mg_l=threshold,
  ).unwrap()
  let factor = 0.0319988 * 1.025
  let rows : Array[Array[Double]] = [[
    sample.equilibrium_umol_kg * factor, sample.saturation_pct, sample.aou_umol_kg,
    if sample.hypoxic { 1 } else { 0 },
  ]]
  for i in 0..<81 {
    let t = i.to_double() / 2
    let eq = @oxygen.solubility(salinity, t).unwrap() * factor
    rows.push([t, eq, oxygen, threshold])
  }
  rows
}

///|
#export_name("light")
pub fn light(depth : Double, kd : Double, upper : Double) -> FixedArray[FixedArray[Double]] {
  write_rows(light_rows(depth, kd, upper))
}

///|
fn light_rows(depth : Double, kd : Double, upper : Double) -> Array[Array[Double]] {
  let layers : Array[@optics.Layer] = [
    { bottom_m: upper, kd_m_inv: kd },
    { bottom_m: 500, kd_m_inv: 0.025 },
  ]
  let a = @optics.light(layers, depth).unwrap()
  let rows : Array[Array[Double]] = [[a.transmittance * 100, a.optical_depth, a.one_percent_m.unwrap()]]
  for i in 0..<126 {
    let z = i.to_double() * 2
    let point = @optics.light(layers, z).unwrap()
    rows.push([z, point.transmittance * 100, point.optical_depth, 1])
  }
  rows
}

///|
#export_name("chlorophyll")
pub fn chlorophyll(month : Double, peak : Double, factor : Double) -> FixedArray[FixedArray[Double]] {
  write_rows(chlorophyll_rows(month, peak, factor))
}

///|
fn chlorophyll_rows(month : Double, peak : Double, factor : Double) -> Array[Array[Double]] {
  let signal : Array[Double?] = Array::makei(48, i => {
    let m = (i % 12 + 1).to_double()
    let baseline = 0.8 + 0.26 * @math.cos((m - 5) * @math.PI / 6)
    if i < 36 {
      Some(baseline * (0.9 + (i / 12).to_double() * 0.1))
    } else {
      let diff = (m - month).abs()
      let dt = diff.min(12.0 - diff)
      Some(baseline + peak * @math.exp(-dt * dt / 1.28))
    }
  })
  let status = @optics.screen(signal, 3, factor).unwrap()
  Array::makei(12, i => {
    let entry = status[i + 36]
    let base = entry.median_mg_m3.unwrap()
    [
      i.to_double() + 1, signal[i + 36].unwrap(), base,
      base * factor, entry.fold_change.unwrap(),
      if entry.elevated.unwrap() { 1 } else { 0 },
    ]
  })
}

///|
#export_name("parProfile")
pub fn par_profile(
  par : FixedArray[FixedArray[Double]], chla : FixedArray[FixedArray[Double]],
  lat : Double, fit : Double, gap : Double,
) -> String {
  par_report(read_rows(par),read_rows(chla),lat,fit,gap).stringify()
}
