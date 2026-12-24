///|
priv struct GridPlan {
  field : String
  background : Double
  signal : Double
  noise : Double
  length_km : Double
  radius_km : Double
  west : Double
  span : Double
  south : Double
  north : Double
  nx : Int32
  ny : Int32
}

///|
fn grid_plan(text : String, domain : String, depths : Int32) -> GridPlan raise {
  guard text.split_once(",") is Some((field, args)) &&
    (field == "ct" || field == "sa" || field == "sigma0") &&
    values(args.to_owned(), 5)
    is [background, signal, noise, length_km, radius_km] &&
    background.abs() <= 100 &&
    signal > 0 &&
    signal <= 100 &&
    noise > 0 &&
    noise <= 100 &&
    noise / signal <= 1.0e6 &&
    length_km >= 1 &&
    length_km <= 500 &&
    radius_km >= 1 &&
    radius_km <= 500 &&
    radius_km <= 3 * length_km else {
    raise @pipeline.Invalid(
      "Expected ct, sa or sigma0, background, signal SD, observation SD, length and radius (1..500 km, radius at most 3 lengths).",
    )
  }
  guard values(domain, 6) is [west, south, east, north, nx, ny] &&
    west.abs() <= 180 &&
    east.abs() <= 180 &&
    south >= -90 &&
    south < north &&
    north <= 90 &&
    nx >= 2 &&
    ny >= 2 &&
    nx.floor() == nx &&
    ny.floor() == ny &&
    depths > 0 &&
    nx * ny * depths.to_double() <= 4096 else {
    raise @pipeline.Invalid(
      "Expected west,south,east,north,nx,ny and 1..4096 total depth cells.",
    )
  }
  let span = if east < west { east + 360 - west } else { east - west }
  guard span > 0 && span < 360 else {
    raise @pipeline.Invalid("Expected distinct meridians.")
  }
  {
    field: field.to_owned(),
    background,
    signal,
    noise,
    length_km,
    radius_km,
    west,
    span,
    south,
    north,
    nx: nx.to_int(),
    ny: ny.to_int(),
  }
}

///|
/// Gaussian covariance in 3D chord distance avoids a seam at the dateline.
/// Neighbor selection uses great-circle distance on the 6371 km sphere.
fn GridPlan::correlation(self : GridPlan, km : Double) -> Double {
  let d = 12742.0 * @math.sin(km / 12742.0) / self.length_km
  @math.exp(-0.5 * d * d)
}

///|
/// Factor the normalized covariance plus independent observation variance.
/// Forward substitution gives projections of both data and cross-covariance.
/// Only the latent field variance is returned, excluding new instrument noise.
/// https://gaussianprocess.org/gpml/chapters/RW2.pdf
fn objective_estimate(
  cfg : GridPlan,
  cov : Array[Array[Double]],
  ids : Array[Int32],
  values : Array[Double],
  cross : Array[Double],
) -> (Double, Double)? {
  let n = ids.length()
  let ratio = cfg.noise / cfg.signal
  let lower = Array::makei(n, i => Array::make(i + 1, 0.0))
  let mut mean = cfg.background
  let mut variance = 1.0
  for i in 0..<n {
    for j in 0..<(i + 1) {
      let mut v = cov[ids[i]][ids[j]]
      for k in 0..<j {
        v -= lower[i][k] * lower[j][k]
      }
      if i == j {
        v += ratio * ratio
        guard v > 1.0e-12 else { return None }
        lower[i][i] = v.sqrt()
      } else {
        lower[i][j] = v / lower[j][j]
        values[i] -= lower[i][j] * values[j]
        cross[i] -= lower[i][j] * cross[j]
      }
    }
    values[i] /= lower[i][i]
    cross[i] /= lower[i][i]
    mean += values[i] * cross[i]
    variance -= cross[i] * cross[i]
  }
  guard variance >= -1.0e-10 else { return None }
  Some((mean, cfg.signal * variance.max(0).sqrt()))
}

///|
fn objective_cell(
  cfg : GridPlan,
  sites : Array[Site],
  cov : Array[Array[Double]],
  level : Int32,
  lon : Double,
  lat : Double,
) -> Json {
  let center : @profiles.Near = { lon, lat, radius_km: cfg.radius_km, }
  let ids = []
  let residuals = []
  let cross = []
  let mut earliest = 0.0
  let mut latest = 0.0
  let mut conflict = false
  for i, s in sites {
    let p = s.sample
    guard p.time_qc == 1 &&
      p.position_qc == 1 &&
      cell_values(s.cells[level]) is Some(v) &&
      center.distance_km(p.lon, p.lat) is Some(km) &&
      km <= cfg.radius_km else {
      continue
    }
    if ids.is_empty() {
      earliest = p.juld
      latest = p.juld
    }
    earliest = earliest.min(p.juld)
    latest = latest.max(p.juld)
    for prior in ids {
      if sites[prior].sample.wmo == p.wmo || cov[i][prior] > 1.0 - 1.0e-12 {
        conflict = true
      }
    }
    let x = match cfg.field {
      "ct" => v.ct_c
      "sa" => v.sa_g_kg
      _ => v.sigma0_kg_m3
    }
    ids.push(i)
    residuals.push(x - cfg.background)
    cross.push(cfg.correlation(km))
  }
  let (status, estimate) = if ids.length() < 2 {
    ("sparse", None)
  } else if conflict {
    ("duplicate", None)
  } else if latest - earliest > 1 {
    ("time_span", None)
  } else if objective_estimate(cfg, cov, ids, residuals, cross) is Some(pair) {
    ("ok", Some(pair))
  } else {
    ("conditioning", None)
  }
  {
    "lon": Json(lon),
    "lat": Json(lat),
    "stations": Json(ids),
    "status": Json(status),
    "value": number(estimate.map(x => x.0)),
    "posterior_sd": number(estimate.map(x => x.1)),
  }
}

///|
fn objective_rows(
  sites : Array[Site],
  depths : Array[Double],
  cfg : GridPlan,
) -> Array[Json] {
  let cov = sites.map(fn(a) {
    let origin : @profiles.Near = {
      lon: a.sample.lon,
      lat: a.sample.lat,
      radius_km: 0,
    }
    sites.map(b => {
      cfg.correlation(origin.distance_km(b.sample.lon, b.sample.lat).unwrap())
    })
  })
  let out : Array[Json] = []
  for i, z in depths {
    let cells = []
    for y in 0..<cfg.ny {
      let lat = cfg.south +
        (cfg.north - cfg.south) * y.to_double() / (cfg.ny - 1).to_double()
      for x in 0..<cfg.nx {
        let raw = cfg.west + cfg.span * x.to_double() / (cfg.nx - 1).to_double()
        let lon = if raw > 180 { raw - 360 } else { raw }
        cells.push(objective_cell(cfg, sites, cov, i, lon, lat))
      }
    }
    out.push({
      "kind": "objective_grid",
      "field": Json(cfg.field),
      "depth_m": Json(z),
      "background": Json(cfg.background),
      "signal_sd": Json(cfg.signal),
      "observation_sd": Json(cfg.noise),
      "length_km": Json(cfg.length_km),
      "radius_km": Json(cfg.radius_km),
      "nx": Json(cfg.nx),
      "ny": Json(cfg.ny),
      "cells": Json::array(cells),
    })
  }
  out
}
