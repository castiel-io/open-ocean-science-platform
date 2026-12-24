///|
/// One primary profile per input file, in the original file order. Sites
/// without eligible levels keep their position so no leg skips over them.
priv struct Site {
  sample : @argo.Profile
  distance_km : Double
  leg_km : Double?
  offset_h : Double?
  link : String
  cells : Array[@seawater.Lookup?]
}

///|
fn section_depths(text : String) -> Array[Double] raise {
  let grid = values(text, 64)
  let mut prev = -1.0
  for z in grid {
    guard z >= 0 && z <= 12000 && z > prev else {
      raise @pipeline.Invalid(
        "Expected increasing section depths in 0..12000 metres.",
      )
    }
    prev = z
  }
  guard !grid.is_empty() else {
    raise @pipeline.Invalid("Missing section depths.")
  }
  grid
}

///|
/// A loose pairing screen, not a test of oceanic simultaneity. Retain
/// distant and asynchronous stations for inspection without joining them.
fn link_status(a : @argo.Profile, b : @argo.Profile, km : Double) -> String {
  if a.wmo == b.wmo {
    "same_float"
  } else if a.time_qc != 1 || b.time_qc != 1 {
    "estimated_time"
  } else if (b.juld - a.juld).abs() > 1 {
    "time_separation"
  } else if km < 1 || km > 500 {
    "distance"
  } else {
    "local"
  }
}

///|
fn transect(
  profiles : Array[@argo.Profile],
  casts : Array[@changes.Cast?],
  depths : Array[Double],
  files : Int32,
) -> Array[Site] raise {
  guard files >= 2 && files <= 32 && profiles.length() == casts.length() else {
    raise @pipeline.Invalid("Expected 2..32 local files for a section.")
  }
  let sites : Array[Site] = []
  let mut distance = 0.0
  for i, p in profiles {
    if p.index != 0 {
      continue
    }
    guard p.scheme == "Primary sampling" &&
      (p.status == "included" || p.status == "no_eligible_data") else {
      raise @pipeline.Invalid(
        "Expected a delayed-mode primary profile with usable time and position first in each file.",
      )
    }
    let mut leg = None
    let mut offset = None
    let mut link = "start"
    if !sites.is_empty() {
      let prev = sites[sites.length() - 1].sample
      let origin : @profiles.Near = {
        lon: prev.lon,
        lat: prev.lat,
        radius_km: 0,
      }
      guard origin.distance_km(p.lon, p.lat) is Some(km) else {
        raise @pipeline.Invalid("Invalid section position.")
      }
      distance += km
      leg = Some(km)
      offset = Some((p.juld - prev.juld) * 24)
      link = link_status(prev, p, km)
    }
    let cells : Array[@seawater.Lookup?] = []
    for z in depths {
      match casts[i] {
        None => cells.push(None)
        Some(c) => {
          guard c.section.at_depth(z) is Some(cell) else {
            raise @pipeline.Invalid("Invalid section depth.")
          }
          cells.push(Some(cell))
        }
      }
    }
    sites.push({
      sample: p,
      distance_km: distance,
      leg_km: leg,
      offset_h: offset,
      link,
      cells,
    })
  }
  guard sites.length() == files else {
    raise @pipeline.Invalid("Missing primary station.")
  }
  sites
}

///|
fn cell_values(cell : @seawater.Lookup?) -> @seawater.Values? {
  match cell {
    Some(Sample(_, v)) | Some(Linear(_, _, v)) => Some(v)
    _ => None
  }
}

///|
fn section_cell(z : Double, cell : @seawater.Lookup?) -> Json {
  let (origin, levels) : (String, Array[Int32]) = match cell {
    Some(Sample(i, _)) => ("sample", [i])
    Some(Linear(i, j, _)) => ("linear", [i, j])
    Some(Gap) => ("gap", [])
    Some(Outside) => ("outside", [])
    None => ("no_data", [])
  }
  let v = cell_values(cell)
  {
    "depth_m": Json(z),
    "method": Json(origin),
    "source_levels": Json(levels),
    "sa_g_kg": number(v.map(x => x.sa_g_kg)),
    "ct_c": number(v.map(x => x.ct_c)),
    "rho_kg_m3": number(v.map(x => x.rho_kg_m3)),
    "sigma0_kg_m3": number(v.map(x => x.sigma0_kg_m3)),
    "speed_m_s": number(v.map(x => x.speed_m_s)),
  }
}

///|
fn section_row(site : Site, index : Int32, depths : Array[Double]) -> Json {
  let p = site.sample
  let levels = []
  for i, z in depths {
    levels.push(section_cell(z, site.cells[i]))
  }
  {
    "kind": "section_station",
    "station": Json(index),
    "wmo": Json(p.wmo),
    "cycle": Json(p.cycle),
    "direction": Json(p.direction),
    "profile": Json(p.index),
    "status": Json(p.status),
    "lat": Json(p.lat),
    "lon": Json(p.lon),
    "juld": Json(p.juld),
    "time_qc": Json(p.time_qc),
    "position_qc": Json(p.position_qc),
    "distance_km": Json(site.distance_km),
    "leg_km": number(site.leg_km),
    "time_offset_h": number(site.offset_h),
    "link": Json(site.link),
    "levels": Json::array(levels),
  }
}
