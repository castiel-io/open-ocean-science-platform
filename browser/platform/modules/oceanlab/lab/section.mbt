///|
#export_name("sectionAnalysis")
pub fn section_analysis(
  first_id : String, first_meta : Array[Double], first : Array[Array[Double]],
  second_id : String, second_meta : Array[Double], second : Array[Array[Double]],
  action : String, args : String, extra : String, grid : String,
) -> String {
  @hydro.lab_section_analysis(
    first_id, first_meta, first, second_id, second_meta, second, action, args, extra, grid,
  ) catch { _ => "null" }
}

///|
#export_name("observedMix")
pub fn observed_mix(
  id : String, meta : Array[Double], rows : Array[Array[Double]], vertices : String,
) -> String {
  @hydro.lab_water_mass(id, meta, rows, vertices) catch { _ => "null" }
}

///|
/// Only paired observed SP, SA, in-situ temperature and sea pressure are
/// used. Missing or unsupported levels stay absent in the returned series.
#export_name("oxygenLevels")
pub fn oxygen_levels(
  water : Array[Array[Double]], o2 : Double, threshold : Double, metric : Bool,
) -> Array[Array[Double]] {
  let value = if metric {
    @oxygen.MilligramsPerLitre(o2)
  } else {
    @oxygen.MicromolesPerKg(o2)
  }
  water.map(r => {
    if r.length() == 4 &&
      @oxygen.at_level(r[0], r[1], r[2], r[3], value, threshold_mg_l=threshold)
      is Some(s) {
      [
        s.pt0_c, s.density_kg_m3, s.equilibrium_umol_kg,
        s.oxygen_umol_kg, s.oxygen_mg_l, s.saturation_pct,
        s.aou_umol_kg, if s.hypoxic { 1.0 } else { 0.0 },
      ]
    } else {
      []
    }
  })
}

///|
#export_name("transectTransport")
pub fn transect_transport(
  ids : Array[String], metas : Array[Array[Double]],
  samples : Array[Array[Array[Double]]], grid : String,
) -> String {
  @hydro.lab_multistation(ids, metas, samples, grid) catch { _ => "null" }
}
