///|
pub(all) suberror TerrainError {
  Invalid(String)
}

///|
fn optional_number(value : Double?) -> Json {
  match value {
    None => Json::null()
    Some(n) => Json(n)
  }
}

///|
fn request(lon : Double, lat : Double) -> Json {
  let points = etopo1_points(lon, lat) catch { _ => return Json::null() }
  let xy : Array[Json] = points.map(p => Json([p.lon, p.lat]))
  {
    "geometryType": "esriGeometryMultipoint",
    "geometry": { "points": Json(xy), "spatialReference": { "wkid": 4326 } },
    "interpolation": "RSP_NearestNeighbor",
    "f": "json",
  }
}

///|
fn patch_report(c : Check) -> Json {
  {
    "status": Json(c.status),
    "wet_cells": Json(c.wet_cells),
    "nearest_m": optional_number(c.nearest_m),
    "min_m": optional_number(c.min_m),
    "max_m": optional_number(c.max_m),
    "margin_m": optional_number(c.margin_m),
  }
}

///|
fn associate(
  rows : Array[@argo.Profile],
  coast : Coastline?,
  etopo : String?,
) -> Json raise {
  guard rows is [site, ..] &&
    site.index == 0 &&
    site.scheme == "Primary sampling" &&
    site.position_qc == 1 &&
    site.lon.abs() <= 180 &&
    site.lat.abs() <= 90 else {
    raise Invalid("Expected a primary profile with a valid QC 1 position.")
  }
  let profiles : Array[Json] = []
  let depths = []
  let mut deepest : Double? = None
  for i, p in rows {
    guard p.wmo == site.wmo &&
      p.cycle == site.cycle &&
      p.direction == site.direction &&
      p.index == i else {
      raise Invalid("Input contains more than one float, cycle or direction.")
    }
    let mut last : Double? = None
    if p.status == "included" {
      guard p.position_qc == 1 &&
        p.lat == site.lat &&
        (p.lon == site.lon || (p.lon.abs() == 180 && site.lon.abs() == 180)) else {
        raise Invalid(
          "Accepted profiles need a common location for one terrain check.",
        )
      }
      for level in p.levels {
        guard @seawater.depth_m(level.p_dbar, p.lat) is Some(z) else {
          raise Invalid("Cannot convert an accepted pressure to depth.")
        }
        depths.push(z)
        last = Some(z)
        deepest = Some(z.max(deepest.unwrap_or(0.0)))
      }
    }
    profiles.push({
      "index": Json(p.index),
      "scheme": Json(p.scheme),
      "mode": Json(p.mode),
      "status": Json(p.status),
      "position_qc": Json(p.position_qc),
      "time_qc": Json(p.time_qc),
      "levels": Json(p.levels.length()),
      "deepest_m": optional_number(last),
    })
  }
  let line : Json = match coast {
    None => Json::null()
    Some(c) => {
      let hit = c.nearest(site.lon, site.lat)
      {
        "segments": Json(c.segments()),
        "segment": Json(hit.segment),
        "distance_km": Json(hit.distance_km),
        "lon": Json(hit.lon),
        "lat": Json(hit.lat),
      }
    }
  }
  let patch : Json = match etopo {
    None => Json::null()
    Some(text) => {
      let grid = etopo1(text, site.lon, site.lat) catch {
        _ =>
          raise Invalid(
            "Expected ten ETOPO1 samples matching this position, resolution and centre.",
          )
      }
      patch_report(grid.check(depths))
    }
  }
  {
    "kind": "terrain",
    "wmo": Json(site.wmo),
    "cycle": Json(site.cycle),
    "direction": Json(site.direction),
    "position_qc": Json(site.position_qc),
    "lon": Json(site.lon),
    "lat": Json(site.lat),
    "levels": Json(depths.length()),
    "deepest_m": optional_number(deepest),
    "profiles": Json(profiles),
    "coast": line,
    "etopo1": patch,
    "etopo1_request": request(site.lon, site.lat),
  }
}

///|
/// Associate one Argo core file with optional local terrain sources. Use
/// only accepted levels at the primary location. A null etopo1_request
/// means the patch would cross a pole. No remote requests are performed.
pub fn profile(
  data : Bytes,
  coast~ : Coastline? = None,
  etopo~ : String? = None,
) -> Json raise {
  let rows = @argo.read(data) catch {
    _ =>
      raise Invalid(
        "Expected an unpacked Argo 3.1 CDF-1 or CDF-2 core profile.",
      )
  }
  associate(rows, coast, etopo)
}
