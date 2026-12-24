///|
/// A quality-screened Argo section and its sampling metadata. Coordinates
/// are in degrees, east and north positive. Use the section's own latitude.
/// Keep the original profile index. Sampling scheme, not index, sets primary.
/// Time QC 1 means good, 8 means estimated. No rate is inferred from dates.
pub(all) struct Cast {
  wmo : String
  cycle : Int32
  profile : Int32
  direction : String
  primary : Bool
  time_qc : Int32
  lon : Double
  lat : Double
  section : @seawater.Section
}

///|
/// Each lookup records its own observed levels, interpolation, gap or
/// coverage boundary. A missing side leaves all five differences absent.
pub(all) struct DepthChange {
  depth_m : Double
  earlier : @seawater.Lookup
  later : @seawater.Lookup
  delta : @seawater.Values?
}

///|
/// All changes are later minus earlier by cycle number. Separation is the
/// shortest great-circle distance between the two positions, not track length.
/// The mixed layer uses a 0.03 kg/m³ threshold relative to 10 m. Heat per
/// unit area spans 10–700 m relative to zero Conservative Temperature.
pub(all) struct Comparison {
  earlier : Cast
  later : Cast
  separation_km : Double
  depths : Array[DepthChange]
  mld_delta_m : Double?
  heat_delta_j_m2 : Double?
}

///|
priv struct Aligned {
  cast : Cast
  grid : Array[@seawater.Lookup]
  mld : Double?
  heat : Double?
}

///|
fn valid(p : Cast) -> Bool {
  guard p.wmo.length() >= 1 && p.wmo.length() <= 8 else { return false }
  for digit in p.wmo {
    if digit < '0' || digit > '9' {
      return false
    }
  }
  p.cycle >= 0 &&
  p.cycle < 99999 &&
  p.profile >= 0 &&
  (p.direction == "A" || p.direction == "D") &&
  (p.time_qc == 1 || p.time_qc == 8) &&
  p.lon.abs() <= 180 &&
  p.lat.abs() <= 90
}

///|
fn align(cast : Cast, depths : Array[Double]) -> Aligned? {
  let grid = []
  for z in depths {
    guard cast.section.at_depth(z) is Some(result) else { return None }
    grid.push(result)
  }
  let (mld, heat) = cast.diagnostics()
  Some({ cast, grid, mld, heat, })
}

///|
/// Return mixed-layer depth in m and 10–700 m heat content in J/m².
/// Missing coverage may invalidate either result independently.
pub fn Cast::diagnostics(self : Cast) -> (Double?, Double?) {
  let ps : Array[@column.Sample] = []
  for r in self.section.readings() {
    ps.push({
      level: r.level,
      depth_m: r.depth_m,
      ct_c: r.values.ct_c,
      rho_kg_m3: r.values.rho_kg_m3,
      sigma0_kg_m3: r.values.sigma0_kg_m3,
    })
  }
  (
    @column.mixed_layer_depth(ps, 10.0, 0.03),
    @column.heat_content(ps, 10.0, 700.0),
  )
}

///|
fn values(lookup : @seawater.Lookup) -> @seawater.Values? {
  match lookup {
    Sample(_, v) | Linear(_, _, v) => Some(v)
    Gap | Outside => None
  }
}

///|
fn delta(a : @seawater.Lookup, b : @seawater.Lookup) -> @seawater.Values? {
  guard values(a) is Some(x) && values(b) is Some(y) else { return None }
  Some({
    sa_g_kg: y.sa_g_kg - x.sa_g_kg,
    ct_c: y.ct_c - x.ct_c,
    rho_kg_m3: y.rho_kg_m3 - x.rho_kg_m3,
    speed_m_s: y.speed_m_s - x.speed_m_s,
    sigma0_kg_m3: y.sigma0_kg_m3 - x.sigma0_kg_m3,
  })
}

///|
fn difference(a : Double?, b : Double?) -> Double? {
  guard a is Some(x) && b is Some(y) else { return None }
  Some(y - x)
}

///|
fn combine(a : Aligned, b : Aligned, depths_m : Array[Double]) -> Comparison? {
  let centre : @profiles.Near = {
    lon: a.cast.lon,
    lat: a.cast.lat,
    radius_km: 0.0,
  }
  guard centre.distance_km(b.cast.lon, b.cast.lat) is Some(separation_km) else {
    return None
  }
  let depths : Array[DepthChange] = []
  for i, depth_m in depths_m {
    let earlier = a.grid[i]
    let later = b.grid[i]
    depths.push({ depth_m, earlier, later, delta: delta(earlier, later), })
  }
  Some({
    earlier: a.cast,
    later: b.cast,
    separation_km,
    depths,
    mld_delta_m: difference(a.mld, b.mld),
    heat_delta_j_m2: difference(a.heat, b.heat),
  })
}

///|
/// Compare primary casts in either input order. Require one float, one
/// direction and distinct cycles. Depths are in metres, positive down.
/// Preserve caller order, including duplicates. Empty depths request only
/// column diagnostics. Non-finite and negative depths are invalid.
pub fn compare(a : Cast, b : Cast, depths_m : Array[Double]) -> Comparison? {
  guard a.primary &&
    b.primary &&
    valid(a) &&
    valid(b) &&
    a.wmo == b.wmo &&
    a.direction == b.direction &&
    a.cycle != b.cycle else {
    return None
  }
  guard align(a, depths_m) is Some(x) && align(b, depths_m) is Some(y) else {
    return None
  }
  if a.cycle < b.cycle {
    combine(x, y, depths_m)
  } else {
    combine(y, x, depths_m)
  }
}

///|
/// Enumerate unique pairs ordered by float, direction and cycle, without
/// reordering the input. Ignore secondary casts. Invalid primary metadata
/// or two primary casts for one float, direction and cycle are ambiguous
/// and return None. Each eligible section is aligned only once.
pub fn pairs(
  casts : Array[Cast],
  depths_m : Array[Double],
) -> Array[Comparison]? {
  for z in depths_m {
    guard z >= 0 && !z.is_inf() else { return None }
  }
  let primary = casts.filter(fn(p) { p.primary })
  for p in primary {
    guard valid(p) else { return None }
  }
  primary.sort_by(fn(a, b) {
    let id = a.wmo.compare(b.wmo)
    if id != 0 {
      return id
    }
    let direction = a.direction.compare(b.direction)
    if direction != 0 {
      return direction
    }
    a.cycle.compare(b.cycle)
  })
  let result = []
  let mut i = 0
  while i < primary.length() {
    let first = primary[i]
    let mut end = i + 1
    while end < primary.length() &&
          primary[end].wmo == first.wmo &&
          primary[end].direction == first.direction {
      if primary[end].cycle == primary[end - 1].cycle {
        return None
      }
      end += 1
    }
    if end - i >= 2 {
      let group = []
      for k in i..<end {
        guard align(primary[k], depths_m) is Some(row) else { return None }
        group.push(row)
      }
      for j, x in group {
        for k in (j + 1)..<group.length() {
          guard combine(x, group[k], depths_m) is Some(pair) else {
            return None
          }
          result.push(pair)
        }
      }
    }
    i = end
  }
  Some(result)
}
