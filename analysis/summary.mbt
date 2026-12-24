///|
/// A complete interval between consecutive original levels. Depth increases
/// downward. N² and its thermal and haline contributions are in s^-2.
/// Overlap means the pressure step is no larger than the sum of the
/// reported pressure errors. It does not establish a pressure reversal.
pub(all) struct Layer {
  top_level : Int32
  bottom_level : Int32
  top_m : Double
  bottom_m : Double
  mid_dbar : Double
  ct_c_per_m : Double
  sa_g_kg_per_m : Double
  sigma0_kg_m3_per_m : Double
  n2 : Double
  thermal : Double
  haline : Double
  pressure_overlap : Bool
}

///|
/// Count all usable intervals, those with negative N², and those with
/// overlapping pressure errors. No uncertainty model is assumed.
/// Steepest CT and salinity gradients retain the sign of the largest
/// nonzero absolute slope. Density gradient and strongest N² are positive
/// maxima only. Equal scores favour the shallower pair.
pub(all) struct Peaks {
  intervals : Int32
  negative : Int32
  pressure_overlap : Int32
  steepest : Layer?
  salinity_gradient : Layer?
  density_gradient : Layer?
  strongest : Layer?
}

///|
/// Diagnostics for a single sampling scheme. The minimum and ray source
/// refer to the entire observed cast. Only the vertical transit is clipped
/// to the requested depths. The 10–700 m heat integral uses CT = 0 °C.
/// When a mixed-layer depth is available, below_mld includes only complete
/// intervals starting at or below it, possibly none.
pub(all) struct Summary {
  minimum : @acoustics.Sample
  vertical : @acoustics.Transit?
  rays : @acoustics.RayPair?
  mld_m : Double?
  heat_j_m2 : Double?
  all : Peaks
  below_mld : Peaks?
}

///|
fn empty_peaks() -> Peaks {
  {
    intervals: 0,
    negative: 0,
    pressure_overlap: 0,
    steepest: None,
    salinity_gradient: None,
    density_gradient: None,
    strongest: None,
  }
}

///|
fn Peaks::record_layer(self : Peaks, pair : Layer) -> Peaks {
  fn rank(current : Layer?, score : (Layer) -> Double) -> Layer? {
    let previous = match current {
      None => 0.0
      Some(x) => score(x)
    }
    if score(pair) > previous {
      Some(pair)
    } else {
      current
    }
  }
  {
    intervals: self.intervals + 1,
    negative: self.negative + (if pair.n2 < 0 { 1 } else { 0 }),
    pressure_overlap: self.pressure_overlap +
    (if pair.pressure_overlap { 1 } else { 0 }),
    steepest: rank(self.steepest, x => x.ct_c_per_m.abs()),
    salinity_gradient: rank(self.salinity_gradient, x => x.sa_g_kg_per_m.abs()),
    density_gradient: rank(self.density_gradient, x => x.sigma0_kg_m3_per_m),
    strongest: rank(self.strongest, x => x.n2),
  }
}

///|
fn aligned(p : @argo.Profile, c : @changes.Cast) -> Bool {
  p.status == "included" &&
  p.mode == "D" &&
  p.position_qc == 1 &&
  (p.time_qc == 1 || p.time_qc == 8) &&
  p.lat.abs() <= 90 &&
  p.lon.abs() <= 180 &&
  p.wmo == c.wmo &&
  p.cycle == c.cycle &&
  p.index == c.profile &&
  p.direction == c.direction &&
  (p.scheme == "Primary sampling") == c.primary &&
  p.time_qc == c.time_qc &&
  p.lon == c.lon &&
  p.lat == c.lat
}

///|
fn parcel(row : @seawater.Reading, p : Double) -> @seawater.Parcel {
  {
    level: row.level,
    p_dbar: p,
    sa_g_kg: row.values.sa_g_kg,
    ct_c: row.values.ct_c,
  }
}

///|
/// Combine an included Argo profile with the cast converted from it.
/// Check identity, sampling scheme, level indices and pressure-derived
/// depths. Primary and secondary profiles are processed separately.
/// Invalid arguments or inconsistent inputs return None. A skipped level
/// or spacing over 100 m breaks continuity, leaving other pairs usable.
/// Vertical transit requires full coverage of 0 <= top_m < bottom_m <= 12000.
/// Rays start at the shallowest sampled minimum, at 0.1..10° from horizontal.
/// Inspect both branch stops before interpreting a turning depth or cycle.
pub fn summarize(
  profile : @argo.Profile,
  cast : @changes.Cast,
  top_m : Double,
  bottom_m : Double,
  angle_deg : Double,
) -> Summary? {
  guard aligned(profile, cast) &&
    top_m >= 0 &&
    bottom_m > top_m &&
    bottom_m <= 12000 &&
    angle_deg >= 0.1 &&
    angle_deg <= 10 else {
    return None
  }
  let rows = cast.section.readings().to_array()
  let levels = profile.levels
  guard rows.length() == levels.length() else { return None }
  let (mld_m, heat_j_m2) = cast.diagnostics()
  let mut all = empty_peaks()
  let mut below = empty_peaks()
  let speeds : Array[@acoustics.Sample] = []
  for i, b in rows {
    let obs = levels[i]
    guard obs.index == b.level &&
      obs.index < profile.slots &&
      obs.p_error >= 0 &&
      obs.p_error < 99999 &&
      @seawater.depth_m(obs.p_dbar, profile.lat) == Some(b.depth_m) else {
      return None
    }
    speeds.push({
      level: b.level,
      depth_m: b.depth_m,
      speed_m_s: b.values.speed_m_s,
    })
    if i == 0 {
      continue
    }
    let a = rows[i - 1]
    let dz = b.depth_m - a.depth_m
    if b.level - a.level != 1 || dz > 100 {
      continue
    }
    let prev = levels[i - 1]
    guard @seawater.buoyancy(
        parcel(a, prev.p_dbar),
        parcel(b, obs.p_dbar),
        profile.lat,
      )
      is Some(v) else {
      return None
    }
    let layer : Layer = {
      top_level: a.level,
      bottom_level: b.level,
      top_m: a.depth_m,
      bottom_m: b.depth_m,
      mid_dbar: v.mid_dbar,
      ct_c_per_m: (b.values.ct_c - a.values.ct_c) / dz,
      sa_g_kg_per_m: (b.values.sa_g_kg - a.values.sa_g_kg) / dz,
      sigma0_kg_m3_per_m: (b.values.sigma0_kg_m3 - a.values.sigma0_kg_m3) / dz,
      n2: v.n2,
      thermal: v.thermal,
      haline: v.haline,
      pressure_overlap: obs.p_dbar - prev.p_dbar <= obs.p_error + prev.p_error,
    }
    guard !layer.ct_c_per_m.is_inf() &&
      !layer.sa_g_kg_per_m.is_inf() &&
      !layer.sigma0_kg_m3_per_m.is_inf() else {
      return None
    }
    all = all.record_layer(layer)
    if mld_m is Some(z) && a.depth_m >= z {
      below = below.record_layer(layer)
    }
  }
  guard @acoustics.minimum(speeds) is Some(minimum) else { return None }
  Some({
    minimum,
    vertical: @acoustics.vertical(speeds, top_m, bottom_m),
    rays: @acoustics.rays(speeds, angle_deg),
    mld_m,
    heat_j_m2,
    all,
    below_mld: mld_m.map(_ => below),
  })
}
