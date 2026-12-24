///|
/// Convert a screened Argo profile to a seawater section for analysis.
/// Keep the complete set of accepted levels or return None. A failed
/// conversion cannot close a sampling gap or produce a partial cast.
pub fn convert(p : @argo.Profile, atlas : @salinity.Atlas) -> @changes.Cast? {
  build_cast(p, fn(sp, pressure, lon, lat) {
    atlas.salinity(sp, pressure, lon, lat)
  })
}

///|
fn build_cast(
  p : @argo.Profile,
  salinity : (Double, Double, Double, Double) -> Double?,
) -> @changes.Cast? {
  guard p.status == "included" &&
    p.mode == "D" &&
    p.position_qc == 1 &&
    (p.time_qc == 1 || p.time_qc == 8) &&
    p.lat.abs() <= 90 &&
    p.lon.abs() <= 180 else {
    return None
  }
  let parcels : Array[@seawater.Parcel] = []
  for r in p.levels {
    guard r.index >= 0 &&
      r.index < p.slots &&
      salinity(r.sp, r.p_dbar, p.lon, p.lat) is Some(sa) &&
      @seawater.conservative_temperature(sa, r.t90_c, r.p_dbar) is Some(ct) else {
      return None
    }
    parcels.push({ level: r.index, p_dbar: r.p_dbar, sa_g_kg: sa, ct_c: ct, })
  }
  guard @seawater.Section::new(parcels, p.lat) is Some(section) else {
    return None
  }
  Some({
    wmo: p.wmo,
    cycle: p.cycle,
    profile: p.index,
    direction: p.direction,
    primary: p.scheme == "Primary sampling",
    time_qc: p.time_qc,
    lon: p.lon,
    lat: p.lat,
    section,
  })
}
