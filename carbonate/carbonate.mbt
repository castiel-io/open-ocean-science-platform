///|
/// Surface equilibrium on the total hydrogen ion scale. Amounts are per
/// kilogram of solution. CO2* combines dissolved CO2 and carbonic acid.
pub(all) struct Equilibrium {
  dic_umol_kg : Double
  ph_total : Double
  co2_star_umol_kg : Double
  bicarbonate_umol_kg : Double
  carbonate_umol_kg : Double
  fco2_uatm : Double
  pco2_uatm : Double
  omega_aragonite : Double
  alkalinity_residual_umol_kg : Double
}

///|
/// Addition of dissolved CO2 at fixed alkalinity, temperature and salinity.
/// Each delta is the value after addition minus the initial value.
pub(all) struct Change {
  before : Equilibrium
  after : Equilibrium
  delta_ph : Double
  hydrogen_change_pct : Double
  delta_pco2_uatm : Double
  delta_carbonate_umol_kg : Double
  delta_omega_aragonite : Double
}

///|
priv struct Constants {
  k0 : Double
  k1 : Double
  k2 : Double
  kb : Double
  kw : Double
  kf : Double
  boron : Double
  fluoride : Double
  fugacity_factor : Double
  calcium_over_ksp : Double
}

///|
/// Dickson, Sabine & Christian (2007), ch. 5, Table 2 and equations
/// 25, 27, 30, 37, 40, 43, 46, 62. T in kelvin, salinity on PSS-78.
/// https://www.ncei.noaa.gov/access/ocean-carbon-acidification-data-system/oceans/Handbook_2007/Chapter5.pdf
fn constants(s : Double, temp_c : Double) -> Constants {
  let t = temp_c + 273.15
  let x = t / 100
  let root = s.sqrt()
  let lnt = @math.ln(t)
  // Weiss (1974). At one atmosphere take the dilute CO2 limit in air.
  let k0 = @math.exp(
    -60.2409 +
    93.4517 / x +
    23.3585 * @math.ln(x) +
    s * (0.023517 - 0.023656 * x + 0.0047036 * x * x),
  )
  let virial = -1636.75 + t * (12.0408 + t * (-0.0327957 + 0.0000316528 * t))
  let cross = 57.7 - 0.118 * t
  let fugacity_factor = @math.exp((virial + 2 * cross) / (82.05737 * t))
  // Lueker et al. (2000), total scale.
  let pk1 = 3633.86 / t -
    61.2172 +
    9.67770 * lnt -
    0.011555 * s +
    0.0001152 * s * s
  let pk2 = 471.78 / t +
    25.9290 -
    3.16967 * lnt -
    0.01781 * s +
    0.0001122 * s * s
  let ln_kb = (
      -8966.90 - 2890.53 * root - 77.942 * s + 1.728 * s * root - 0.0996 * s * s
    ) /
    t +
    148.0248 +
    137.1942 * root +
    1.62142 * s -
    (24.4344 + 25.085 * root + 0.2474 * s) * lnt +
    0.053105 * t * root
  let ln_kw = 148.9652 -
    13847.26 / t -
    23.6521 * lnt +
    root * (118.67 / t - 5.977 + 1.0495 * lnt) -
    0.01615 * s
  let ln_kf = 874.0 / t - 9.68 + 0.111 * root
  let chlorinity = s / 1.80655
  // Mucci (1983), apparent aragonite solubility product at one atm.
  // https://doi.org/10.2475/ajs.283.7.780
  let log_ksp = -171.945 -
    0.077993 * t +
    2903.293 / t +
    71.595 * @math.log10(t) +
    root * (-0.068393 + 0.0017276 * t + 88.135 / t) -
    0.10018 * s +
    0.0059415 * root * s
  {
    k0,
    k1: @math.pow(10.0, -pk1),
    k2: @math.pow(10.0, -pk2),
    kb: @math.exp(ln_kb),
    kw: @math.exp(ln_kw),
    kf: @math.exp(ln_kf),
    boron: 0.000232 * chlorinity / 10.811,
    fluoride: 0.000067 * chlorinity / 18.9984,
    fugacity_factor,
    calcium_over_ksp: 0.02127 * chlorinity / 40.078 / @math.pow(10.0, log_ksp),
  }
}

///|
/// Total alkalinity in mol/kg. The total hydrogen term approximates
/// free hydrogen plus bisulfate. HF is handled separately. Nutrient,
/// ammonia, sulfide and organic alkalinities are omitted.
fn Constants::alkalinity(self : Constants, dic : Double, h : Double) -> Double {
  let d = h * h + self.k1 * (h + self.k2)
  let carbon = dic * self.k1 * (h + 2 * self.k2) / d
  let borate = self.boron * self.kb / (self.kb + h)
  let hf = self.fluoride * h / (self.kf + h)
  carbon + borate + self.kw / h - h - hf
}

///|
/// Solve total alkalinity and dissolved inorganic carbon (both µmol/kg).
/// Only surface seawater, 20..40 SP and 9..33 °C. Reject unbracketed
/// equilibria instead of clipping the solution to the pH bounds.
pub fn equilibrate(
  sp : Double,
  temp_c : Double,
  ta_umol_kg : Double,
  dic_umol_kg : Double,
) -> Equilibrium? {
  guard sp >= 20 &&
    sp <= 40 &&
    temp_c >= 9 &&
    temp_c <= 33 &&
    ta_umol_kg >= 500 &&
    ta_umol_kg <= 3500 &&
    dic_umol_kg >= 500 &&
    dic_umol_kg <= 3500 else {
    return None
  }
  let c = constants(sp, temp_c)
  let ta = ta_umol_kg * 1.0e-6
  let dic = dic_umol_kg * 1.0e-6
  let mut low = 1.0e-9
  let mut high = 1.0e-7
  // Every contribution decreases monotonically with total H+.
  guard c.alkalinity(dic, low) >= ta && c.alkalinity(dic, high) <= ta else {
    return None
  }
  for _ in 0..<60 {
    let h = (low + high) / 2
    if c.alkalinity(dic, h) > ta {
      low = h
    } else {
      high = h
    }
  }
  let h = (low + high) / 2
  let residual = (c.alkalinity(dic, h) - ta) * 1.0e6
  let ratio = dic_umol_kg / (h * h + c.k1 * (h + c.k2))
  let co2 = ratio * h * h
  let carbonate = ratio * c.k1 * c.k2
  let fco2 = co2 / c.k0
  let pco2 = fco2 / c.fugacity_factor
  guard residual.abs() <= 1.0e-8 && pco2 > 0 && pco2 <= 10000 else {
    return None
  }
  Some({
    dic_umol_kg,
    ph_total: -@math.log10(h),
    co2_star_umol_kg: co2,
    bicarbonate_umol_kg: ratio * h * c.k1,
    carbonate_umol_kg: carbonate,
    fco2_uatm: fco2,
    pco2_uatm: pco2,
    omega_aragonite: 1.0e-6 * carbonate * c.calcium_over_ksp,
    alkalinity_residual_umol_kg: residual,
  })
}

///|
/// A closed-water perturbation with no further gas exchange, mixing or
/// mineral response. Both states must lie in the supported range.
pub fn add_carbon(
  sp : Double,
  temp_c : Double,
  ta_umol_kg : Double,
  dic_umol_kg : Double,
  added_umol_kg : Double,
) -> Change? {
  guard added_umol_kg >= 0 &&
    added_umol_kg <= 500 &&
    equilibrate(sp, temp_c, ta_umol_kg, dic_umol_kg) is Some(before) &&
    equilibrate(sp, temp_c, ta_umol_kg, dic_umol_kg + added_umol_kg)
    is Some(after) else {
    return None
  }
  let delta_ph = after.ph_total - before.ph_total
  Some({
    before,
    after,
    delta_ph,
    hydrogen_change_pct: 100 * (@math.pow(10, -delta_ph) - 1),
    delta_pco2_uatm: after.pco2_uatm - before.pco2_uatm,
    delta_carbonate_umol_kg: after.carbonate_umol_kg - before.carbonate_umol_kg,
    delta_omega_aragonite: after.omega_aragonite - before.omega_aragonite,
  })
}
