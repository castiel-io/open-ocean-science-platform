///|
/// JavaScript passes plain arrays. Only FixedArray crosses this boundary.
fn read_rows(rows : FixedArray[FixedArray[Double]]) -> Array[Array[Double]] {
  Array::from_fixed_array(rows).map(row => Array::from_fixed_array(row))
}

///|
fn write_rows(rows : Array[Array[Double]]) -> FixedArray[FixedArray[Double]] {
  FixedArray::makei(rows.length(), i => FixedArray::from_array(rows[i]))
}

///|
#export_name("sectionAnalysis")
pub fn section_analysis(
  first_id : String, first_meta : FixedArray[Double], first : FixedArray[FixedArray[Double]],
  second_id : String, second_meta : FixedArray[Double], second : FixedArray[FixedArray[Double]],
  action : String, args : String, extra : String, grid : String,
) -> String {
  let first_meta = Array::from_fixed_array(first_meta)
  let first = read_rows(first)
  let second_meta = Array::from_fixed_array(second_meta)
  let second = read_rows(second)
  @hydro.lab_section_analysis(
    first_id, first_meta, first, second_id, second_meta, second, action, args, extra, grid,
  ) catch { _ => "null" }
}

///|
#export_name("observedMix")
pub fn observed_mix(
  id : String, meta : FixedArray[Double], rows : FixedArray[FixedArray[Double]], vertices : String,
) -> String {
  let meta = Array::from_fixed_array(meta)
  let rows = read_rows(rows)
  @hydro.lab_water_mass(id, meta, rows, vertices) catch { _ => "null" }
}

///|
/// Only paired observed SP, SA, in-situ temperature and sea pressure are
/// used. Missing or unsupported levels stay absent in the returned series.
#export_name("oxygenLevels")
pub fn oxygen_levels(
  water : FixedArray[FixedArray[Double]], o2 : Double, threshold : Double, metric : Bool,
) -> FixedArray[FixedArray[Double]] {
  let water = read_rows(water)
  write_rows(oxygen_levels_rows(water, o2, threshold, metric))
}

///|
fn oxygen_levels_rows(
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
  ids : FixedArray[String], metas : FixedArray[FixedArray[Double]],
  samples : FixedArray[FixedArray[FixedArray[Double]]], grid : String,
) -> String {
  let ids = Array::from_fixed_array(ids)
  let metas = read_rows(metas)
  let samples = Array::from_fixed_array(samples).map(read_rows)
  @hydro.lab_multistation(ids, metas, samples, grid) catch { _ => "null" }
}

///|
/// Columns: original level, pressure, T90, SP, SA, adjusted DOXY, error, T/S QC.
#export_name("oxygenCast")
pub fn oxygen_cast(rows : FixedArray[FixedArray[Double]], lat : Double) -> FixedArray[FixedArray[Double]] {
  let rows = read_rows(rows)
  write_rows(oxygen_cast_rows(rows, lat))
}

///|
fn oxygen_cast_rows(rows : Array[Array[Double]], lat : Double) -> Array[Array[Double]] {
  rows.map(r => {
    guard r.length() == 9 &&
      @seawater.depth_m(r[1], lat) is Some(z) &&
      @oxygen.paired_level(r[3], r[4], r[2], r[1], MicromolesPerKg(r[5])) is Some(pair) else {
      return []
    }
    let d = pair.diagnostic
    [z,d.oxygen_mg_l,d.density_kg_m3,d.saturation_pct,d.aou_umol_kg,d.equilibrium_umol_kg,
      d.pt0_c,pair.ct_c,pair.sigma0_kg_m3]
  })
}

///|
fn paired_rows(points : Array[Array[Double]]) -> Array[@oxygen.PairedSample?] {
  points.map(r => {
    if r.length() == 5 {
      Some({
        sample: {index:r[0].to_int(), depth_m:r[1], oxygen_mg_l:r[2]},
        ct_c:r[3], sigma0_kg_m3:r[4],
      })
    } else { None }
  })
}

///|
#export_name("hypoxia")
pub fn hypoxia(points : FixedArray[FixedArray[Double]], threshold : Double, gap : Double) -> String {
  let points = read_rows(points)
  let samples = paired_rows(points)
  guard @oxygen.structure(samples, threshold_mg_l=threshold, max_gap_m=gap) is Some(groups) else {
    return "null"
  }
  Json(groups.map(segment)).stringify()
}

///|
#export_name("compareCycles")
pub fn compare_cycles(
  wmo : String, direction : String, meta : FixedArray[Double],
  first : FixedArray[FixedArray[Double]], second : FixedArray[FixedArray[Double]], threshold : Double, gap : Double,
) -> String {
  let meta = Array::from_fixed_array(meta)
  let first = read_rows(first)
  let second = read_rows(second)
  fn cast(i : Int, rows : Array[Array[Double]]) -> @oxygen.Cast {
    {wmo,direction,cycle:meta[i].to_int(),juld:meta[i+1],lon:meta[i+2],lat:meta[i+3],
      samples:paired_rows(rows)}
  }
  guard meta.length()==8 &&
    @oxygen.compare_cycles(cast(0,first),cast(4,second),threshold_mg_l=threshold,max_gap_m=gap)
      is Some(c) else {return "null"}
  change_report(c,true).stringify()
}

///|
#export_name("ecology")
pub fn ecology(
  points : FixedArray[FixedArray[Double]], pigments : FixedArray[FixedArray[Double]],
  rejected : FixedArray[Double], threshold : Double, gap : Double,
) -> String {
  let points = read_rows(points)
  let pigments = read_rows(pigments)
  let rejected = Array::from_fixed_array(rejected)
  ecology_report(paired_rows(points), pigments, rejected.map(i => i.to_int()), threshold, gap).stringify()
}
