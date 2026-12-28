///|
fn par_report(
  par : Array[Array[Double]],
  chla : Array[Array[Double]],
  lat : Double,
  fit : Double,
  gap : Double,
) -> Json {
  fn points(data : Array[Array[Double]]) -> Array[@optics.OpticalPoint] {
    let rows : Array[@optics.OpticalPoint] = []
    for row in data {
      guard row.length() == 6 && @seawater.depth_m(row[1], lat) is Some(z) else {
        return []
      }
      rows.push({ depth_m: z, value: row[2], split: row[5] != 0, })
    }
    rows
  }
  let p = points(par)
  let c = points(chla)
  guard c.length() == chla.length() &&
    @optics.analyze_par(p, c, fit_m=fit, max_gap_m=gap) is Some(s) else {
    return Json::null()
  }
  fn series(rows : Array[@optics.OpticalPoint]) -> Json {
    let out : Array[Json] = []
    for i, v in rows {
      let split = i > 0 && (v.split || v.depth_m - rows[i - 1].depth_m > gap)
      out.push([Json(v.depth_m), Json(v.value), Json(split)])
    }
    Json(out)
  }
  {
    "fit_m": Json(fit),
    "gap_m": Json(gap),
    "status": Json(s.status),
    "fit_count": Json(s.fit_count),
    "r2": s.r2.map(x => Json(x)).unwrap_or(Json::null()),
    "surface": s.surface.map(x => Json(x)).unwrap_or(Json::null()),
    "upper_kd": s.upper_kd.map(x => Json(x)).unwrap_or(Json::null()),
    "one_percent_m": s.one_percent_m.map(x => Json(x)).unwrap_or(Json::null()),
    "mean_kd": s.mean_kd.map(x => Json(x)).unwrap_or(Json::null()),
    "bracket": s.bracket.map(x => Json(x)).unwrap_or(Json::null()),
    "peak": s.peak.map(x => Json(x)).unwrap_or(Json::null()),
    "edge": Json(s.edge),
    "peak_par": s.peak_par.map(x => Json(x)).unwrap_or(Json::null()),
    "peak_percent": s.peak_percent.map(x => Json(x)).unwrap_or(Json::null()),
    "offset_m": s.offset_m.map(x => Json(x)).unwrap_or(Json::null()),
    "par": series(p),
    "chla": series(c),
  }
}
