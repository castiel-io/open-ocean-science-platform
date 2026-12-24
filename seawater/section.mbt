///|
/// Properties at a sampled or requested depth. Units are given in field names.
pub(all) struct Values {
  sa_g_kg : Double
  ct_c : Double
  rho_kg_m3 : Double
  speed_m_s : Double
  sigma0_kg_m3 : Double
}

///|
pub(all) struct Reading {
  level : Int32
  depth_m : Double
  values : Values
}

///|
/// The level numbers identify the original observations used in a lookup.
pub(all) enum Lookup {
  Sample(Int32, Values)
  Linear(Int32, Int32, Values)
  Gap
  Outside
}

///|
/// A validated cast in increasing depth order, ready for repeated queries.
pub struct Section {
  priv rows : Array[Reading]
}

///|
pub fn Section::new(parcels : Array[Parcel], lat : Double) -> Section? {
  guard !parcels.is_empty() else { return None }
  let rows : Array[Reading] = []
  for i, p in parcels {
    guard p.level >= 0 &&
      depth_m(p.p_dbar, lat) is Some(z) &&
      state(p.sa_g_kg, p.ct_c, p.p_dbar) is Some(s) else {
      return None
    }
    if i > 0 && (p.level <= rows[i - 1].level || z <= rows[i - 1].depth_m) {
      return None
    }
    rows.push({
      level: p.level,
      depth_m: z,
      values: {
        sa_g_kg: p.sa_g_kg,
        ct_c: p.ct_c,
        rho_kg_m3: s.rho_kg_m3,
        speed_m_s: s.speed_m_s,
        sigma0_kg_m3: s.sigma0_kg_m3,
      },
    })
  }
  Some({ rows, })
}

///|
pub fn Section::readings(self : Section) -> Iter[Reading] {
  self.rows.iter()
}

///|
/// Compute properties at the sampled levels first, then interpolate those
/// properties in depth. Exact endpoints remain usable next to gaps.
/// A non-finite or negative depth is invalid. Never extrapolate.
pub fn Section::at_depth(self : Section, target_m : Double) -> Lookup? {
  guard target_m >= 0 && !target_m.is_inf() else { return None }
  let ps = self.rows
  let mut lo = 0
  let mut hi = ps.length()
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    if ps[mid].depth_m < target_m {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  if lo == ps.length() {
    return Some(Outside)
  }
  let b = ps[lo]
  if b.depth_m == target_m {
    return Some(Sample(b.level, b.values))
  }
  if lo == 0 {
    return Some(Outside)
  }
  let a = ps[lo - 1]
  let dz = b.depth_m - a.depth_m
  if b.level - a.level != 1 || dz > 100 {
    return Some(Gap)
  }
  let w = (target_m - a.depth_m) / dz
  fn mix(x : Double, y : Double) -> Double {
    x + w * (y - x)
  }
  let x = a.values
  let y = b.values
  Some(
    Linear(a.level, b.level, {
      sa_g_kg: mix(x.sa_g_kg, y.sa_g_kg),
      ct_c: mix(x.ct_c, y.ct_c),
      rho_kg_m3: mix(x.rho_kg_m3, y.rho_kg_m3),
      speed_m_s: mix(x.speed_m_s, y.speed_m_s),
      sigma0_kg_m3: mix(x.sigma0_kg_m3, y.sigma0_kg_m3),
    }),
  )
}
