///|
/// Depth increases downwards. A break excludes the interval above this row.
pub(all) struct OpticalPoint {
  depth_m : Double
  value : Double
  split : Bool
}

///|
pub(all) struct ParAnalysis {
  status : String
  fit_count : Int32
  r2 : Double?
  surface : Double?
  upper_kd : Double?
  one_percent_m : Double?
  mean_kd : Double?
  bracket : Int32?
  peak : Int32?
  edge : Bool
  peak_par : Double?
  peak_percent : Double?
  offset_m : Double?
}

///|
fn ordered(rows : Array[OpticalPoint], positive : Bool) -> Bool {
  let mut prev = -1.0
  for p in rows {
    guard p.depth_m >= 0 &&
      p.depth_m <= 11000 &&
      p.depth_m > prev &&
      p.value >= 0 &&
      p.value < 99999 &&
      (!positive || p.value > 0) else {
      return false
    }
    prev = p.depth_m
  }
  true
}

///|
fn separated(a : OpticalPoint, b : OpticalPoint, gap : Double) -> Bool {
  b.split || b.depth_m - a.depth_m > gap
}

///|
/// Only interpolate inside a continuous interval. An exact sample needs no neighbour.
fn at_depth(rows : Array[OpticalPoint], z : Double, gap : Double) -> Double? {
  for i, b in rows {
    if b.depth_m == z {
      return Some(b.value)
    }
    if b.depth_m > z {
      guard i > 0 else { return None }
      let a = rows[i - 1]
      guard !separated(a, b, gap) else { return None }
      let f = (z - a.depth_m) / (b.depth_m - a.depth_m)
      return Some(
        @math.exp((1 - f) * @math.ln(a.value) + f * @math.ln(b.value)),
      )
    }
  }
  None
}

///|
/// Fit ln(PAR) over the connected upper window. The fitted slope is not
/// extended to depth. The first 1% crossing needs a measured bracket.
pub fn analyze_par(
  par : Array[OpticalPoint],
  chla : Array[OpticalPoint],
  fit_m~ : Double = 10,
  max_gap_m~ : Double = 5,
) -> ParAnalysis? {
  guard !par.is_empty() &&
    ordered(par, true) &&
    ordered(chla, false) &&
    fit_m >= 5 &&
    fit_m <= 20 &&
    max_gap_m > 0 &&
    max_gap_m <= 20 else {
    return None
  }
  let mut peak = None
  let mut edge = false
  let mut peak_par = None
  if !chla.is_empty() {
    let mut j = 0
    for i, p in chla {
      if p.value > chla[j].value {
        j = i
      }
    }
    peak = Some(j)
    edge = j == 0 ||
      j + 1 == chla.length() ||
      separated(chla[j - 1], chla[j], max_gap_m) ||
      separated(chla[j], chla[j + 1], max_gap_m)
    peak_par = at_depth(par, chla[j].depth_m, max_gap_m)
  }
  let mut n = 0
  let mut x = 0.0
  let mut y = 0.0
  for i, p in par {
    if p.depth_m > fit_m || (i > 0 && separated(par[i - 1], p, max_gap_m)) {
      break
    }
    n += 1
    x += p.depth_m
    y += @math.ln(p.value)
  }
  let base : ParAnalysis = {
    status: "coverage",
    fit_count: n,
    r2: None,
    surface: None,
    upper_kd: None,
    one_percent_m: None,
    mean_kd: None,
    bracket: None,
    peak,
    edge,
    peak_par,
    peak_percent: None,
    offset_m: None,
  }
  if par[0].depth_m > 2 {
    return Some({ ..base, status: "deep_start", })
  }
  if n < 5 || par[n - 1].depth_m - par[0].depth_m < fit_m * 0.5 {
    return Some(base)
  }
  x /= n.to_double()
  y /= n.to_double()
  let mut xx = 0.0
  let mut xy = 0.0
  let mut yy = 0.0
  for i in 0..<n {
    let dx = par[i].depth_m - x
    let dy = @math.ln(par[i].value) - y
    xx += dx * dx
    xy += dx * dy
    yy += dy * dy
  }
  guard xy < 0 && yy > 0 else { return Some({ ..base, status: "slope", }) }
  let r2 = (xy * xy / (xx * yy)).min(1.0)
  let kd = -xy / xx
  let surface = @math.exp(y + kd * x)
  let fit = { ..base, r2: Some(r2), }
  guard r2 >= 0.8 else { return Some({ ..fit, status: "scatter", }) }
  guard surface >= 20 && surface < 99999 && par[0].value > surface * 0.01 else {
    return Some({ ..fit, status: "reference", })
  }
  let reference = {
    ..fit,
    surface: Some(surface),
    upper_kd: Some(kd),
    status: "short",
    peak_percent: peak_par.map(v => 100 * v / surface),
  }
  for i in 1..<par.length() {
    let a = par[i - 1]
    let b = par[i]
    if separated(a, b, max_gap_m) {
      return Some({ ..reference, status: "gap", })
    }
    if b.value <= surface * 0.01 {
      let f = (@math.ln(a.value) - @math.ln(surface * 0.01)) /
        (@math.ln(a.value) - @math.ln(b.value))
      let z = a.depth_m + f * (b.depth_m - a.depth_m)
      return Some({
        ..reference,
        status: "ok",
        bracket: Some(i),
        one_percent_m: Some(z),
        mean_kd: Some(@math.ln(100.0) / z),
        offset_m: peak.map(i => chla[i].depth_m - z),
      })
    }
  }
  Some(reference)
}
