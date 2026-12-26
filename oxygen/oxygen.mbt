///|
/// Measured dissolved molecular oxygen, per kilogram or per litre of
/// in-situ seawater. No missing sentinel or implicit unit conversion.
pub(all) enum Observation {
  MicromolesPerKg(Double)
  MilligramsPerLitre(Double)
}

///|
pub(all) struct Diagnostic {
  pt0_c : Double
  density_kg_m3 : Double
  equilibrium_umol_kg : Double
  oxygen_umol_kg : Double
  oxygen_mg_l : Double
  saturation_pct : Double
  aou_umol_kg : Double
  threshold_mg_l : Double
  hypoxic : Bool
}

///|
/// Garcia & Gordon (1992, corrected 1993), Benson & Krause fit in µmol/kg.
/// Air saturated with water vapour at 101325 Pa. SP is Practical Salinity,
/// pt0_c is ITS-90 potential temperature referred to zero sea pressure.
/// https://www.teos-10.org/pubs/gsw/html/gsw_O2sol_SP_pt.html
pub fn solubility(sp : Double, pt0_c : Double) -> Double? {
  guard sp >= 0 && sp <= 40 && pt0_c >= -2 && pt0_c <= 40 else { return None }
  let t68 = 1.00024 * pt0_c
  let s = @math.ln((298.15 - t68) / (273.15 + t68))
  let s2 = s * s
  let freshwater = 5.80871 +
    3.20291 * s +
    s2 * (4.17887 + 5.10006 * s) +
    s2 * s2 * (-0.0986643 + 3.80369 * s)
  let salting = 0.00701577 +
    0.00770028 * s +
    s2 * (0.0113864 + 0.00951519 * s) +
    2.75915e-7 * sp
  Some(@math.exp(freshwater - sp * salting))
}

///|
/// Saturation and apparent oxygen utilization compare a measured sample
/// to the surface equilibrium reference. Supersaturation gives negative
/// AOU. Use in-situ density to compare a mass-based sample with a volume
/// threshold. A sample exactly on that threshold is not flagged.
pub fn diagnose(
  sp : Double,
  pt0_c : Double,
  density_kg_m3 : Double,
  observation : Observation,
  threshold_mg_l~ : Double = 2.0,
) -> Diagnostic? {
  guard solubility(sp, pt0_c) is Some(equilibrium_umol_kg) &&
    density_kg_m3 >= 950 &&
    density_kg_m3 <= 1100 &&
    threshold_mg_l > 0 &&
    threshold_mg_l <= 20 else {
    return None
  }
  // O2 molar mass 31.9988 g/mol. Convert kg/m³ to kg/L.
  let factor = 0.0319988 * (density_kg_m3 / 1000)
  let (oxygen_umol_kg, oxygen_mg_l) = match observation {
    MicromolesPerKg(x) => (x, x * factor)
    MilligramsPerLitre(x) => (x / factor, x)
  }
  guard oxygen_umol_kg >= 0 && oxygen_umol_kg <= 1000 else { return None }
  Some({
    pt0_c,
    density_kg_m3,
    equilibrium_umol_kg,
    oxygen_umol_kg,
    oxygen_mg_l,
    saturation_pct: 100.0 * oxygen_umol_kg / equilibrium_umol_kg,
    aou_umol_kg: equilibrium_umol_kg - oxygen_umol_kg,
    threshold_mg_l,
    hypoxic: oxygen_mg_l < threshold_mg_l,
  })
}

///|
/// Use matched Practical and Absolute Salinity at one level. The caller
/// supplies a measured oxygen concentration, not estimated from T and S.
pub fn at_level(
  sp : Double,
  sa_g_kg : Double,
  t90_c : Double,
  p_dbar : Double,
  observation : Observation,
  threshold_mg_l~ : Double = 2.0,
) -> Diagnostic? {
  guard paired_level(sp, sa_g_kg, t90_c, p_dbar, observation, threshold_mg_l~)
    is Some(pair) else {
    return None
  }
  Some(pair.diagnostic)
}

///|
/// Hydrographic properties from the same water sample as the oxygen reading.
pub(all) struct PairedDiagnostic {
  diagnostic : Diagnostic
  ct_c : Double
  sigma0_kg_m3 : Double
}

///|
pub fn paired_level(
  sp : Double,
  sa_g_kg : Double,
  t90_c : Double,
  p_dbar : Double,
  observation : Observation,
  threshold_mg_l~ : Double = 2.0,
) -> PairedDiagnostic? {
  guard @seawater.potential_temperature_0(sa_g_kg, t90_c, p_dbar) is Some(pt) &&
    @seawater.conservative_temperature(sa_g_kg, t90_c, p_dbar) is Some(ct) &&
    @seawater.state(sa_g_kg, ct, p_dbar) is Some(state) else {
    return None
  }
  guard diagnose(sp, pt, state.rho_kg_m3, observation, threshold_mg_l~)
    is Some(diagnostic) else {
    return None
  }
  Some({ diagnostic, ct_c: ct, sigma0_kg_m3: state.sigma0_kg_m3, })
}
