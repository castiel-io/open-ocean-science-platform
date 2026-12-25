///|
fn transport_grid(text : String) -> (Double, Array[Double]) raise {
  let (reference, edges) = parse_pressures(text)
  guard edges.length() >= 2 else {
    raise @pipeline.Invalid(
      "Supply reference pressure and 2..64 increasing pressure bounds in dbar.",
    )
  }
  for i in 1..<edges.length() {
    guard edges[i] > edges[i - 1] else {
      raise @pipeline.Invalid("Transport pressure bounds must increase.")
    }
  }
  (reference, edges)
}

///|
/// Include every original pressure from either profile inside the working
/// interval, as well as all user boundaries and the reference isobar.
fn joint_grid(
  a : Station,
  b : Station,
  reference : Double,
  edges : Array[Double],
) -> Array[Double] {
  let lo = reference.min(edges[0])
  let hi = reference.max(edges[edges.length() - 1])
  let points = [reference]
  points.append(edges)
  for cast in [a, b] {
    for k in cast.knots {
      if k.p > lo && k.p < hi {
        points.push(k.p)
      }
    }
  }
  points.sort()
  let unique = []
  for p in points {
    if unique.is_empty() || p > unique[unique.length() - 1] {
      unique.push(p)
    }
  }
  unique
}

///|
/// One forward scan of observed intervals, then accumulate dynamic height
/// away from the reference. A gap disconnects all levels beyond it.
fn height_profile(
  knots : Array[Knot],
  grid : Array[Double],
  reference : Double,
) -> Array[Double?] {
  let n = grid.length()
  let out : Array[Double?] = Array::make(n, None)
  guard height(knots, reference, reference) is Some(_) else { return out }
  let mut pivot = 0
  let mut k = 1
  for j in 1..<n {
    let p = grid[j - 1]
    let q = grid[j]
    if q == reference {
      pivot = j
    }
    while k < knots.length() && knots[k].p < q {
      k += 1
    }
    if k >= knots.length() {
      continue
    }
    let a = knots[k - 1]
    let b = knots[k]
    if p < a.p || b.level - a.level != 1 || b.depth - a.depth > 100 {
      continue
    }
    let f = (p - a.p + (q - a.p)) / (2.0 * (b.p - a.p))
    out[j] = Some((q - p) * 10000 * (a.anomaly + f * (b.anomaly - a.anomaly)))
  }
  // Before the first pass out[j] holds the contribution of (j-1,j).
  let mut above = Some(0.0)
  for j = pivot; j > 0; j = j - 1 {
    let layer = out[j]
    out[j] = above
    above = if above is Some(x) && layer is Some(y) {
      Some(x + y)
    } else {
      None
    }
  }
  out[0] = above
  for j in (pivot + 1)..<n {
    out[j] = if out[j - 1] is Some(x) && out[j] is Some(y) {
      Some(x - y)
    } else {
      None
    }
  }
  out
}

///|
/// A section-normal velocity is positive left of the ordered station pair.
/// Integrate over the mean depth of each isobar at the two latitudes.
fn leg_transport(
  a : Station,
  b : Station,
  reference : Double,
  edges : Array[Double],
) -> (Array[Json], Double?, Int32, Double) raise {
  let (km, f) = geometry(a.sample, b.sample)
  let width = km * 1000
  let grid = joint_grid(a, b, reference, edges)
  let left = height_profile(a.knots, grid, reference)
  let right = height_profile(b.knots, grid, reference)
  let speed : Array[Double?] = Array::makei(grid.length(), fn(i) {
    if left[i] is Some(x) && right[i] is Some(y) {
      Some((y - x) / (width * f))
    } else {
      None
    }
  })
  fn depth(i : Int32) -> Double {
    (
      @seawater.depth_m(grid[i], a.sample.lat).unwrap() +
      @seawater.depth_m(grid[i], b.sample.lat).unwrap()
    ) *
    0.5
  }
  let mut j = 0
  while grid[j] < edges[0] {
    j += 1
  }
  let mut z = depth(j)
  let layers : Array[Json] = []
  let mut eligible = 0
  let mut sum = 0.0
  for k in 1..<edges.length() {
    let start = j
    let top = z
    let mut valid = true
    let mut volume = 0.0
    while grid[j] < edges[k] {
      let next = depth(j + 1)
      if speed[j] is Some(u) && speed[j + 1] is Some(v) {
        volume += (u + v) * 0.5 * (next - z) * width
      } else {
        valid = false
      }
      z = next
      j += 1
    }
    let sv = if valid {
      eligible += 1
      sum += volume
      Some(volume * 1.0e-6)
    } else {
      None
    }
    layers.push({
      "top_dbar": Json(edges[k - 1]),
      "bottom_dbar": Json(edges[k]),
      "mean_top_m": Json(top),
      "mean_bottom_m": Json(z),
      "top_left_relative_m_s": number(speed[start]),
      "bottom_left_relative_m_s": number(speed[j]),
      "intervals": Json(j - start),
      "left_relative_sv": number(sv),
    })
  }
  let total = if eligible == layers.length() {
    Some(sum * 1.0e-6)
  } else {
    None
  }
  (layers, total, eligible, f)
}

///|
fn transport_rows(
  rows : Array[@argo.Profile],
  casts : Array[@changes.Cast?],
  count : Int32,
  reference : Double,
  edges : Array[Double],
) -> Array[Json] raise {
  let sites = transect(rows, casts, [], count)
  transport_for_sites(rows, casts, sites, reference, edges)
}

///|
/// A joint study has already screened the sites and measured every leg.
/// Keep the original profile indices when looking up pressure observations.
fn transport_for_sites(
  rows : Array[@argo.Profile],
  casts : Array[@changes.Cast?],
  sites : Array[Site],
  reference : Double,
  edges : Array[Double],
) -> Array[Json] raise {
  let stations : Array[Station?] = []
  let mut first = sites[0].sample.juld
  let mut last = first
  let ids = []
  let mut repeated = false
  for i, p in rows {
    if p.index != 0 {
      continue
    }
    first = first.min(p.juld)
    last = last.max(p.juld)
    if ids.contains(p.wmo) {
      repeated = true
    }
    ids.push(p.wmo)
    if casts[i] is Some(c) &&
      p.time_qc == 1 &&
      p.lat.abs() >= 5 &&
      p.lat.abs() < 90 {
      stations.push(Some(station(p, c)))
    } else {
      stations.push(None)
    }
  }
  let out = [Json::null()]
  let mut complete = 0
  let mut sum = 0.0
  for i in 1..<sites.length() {
    let a = sites[i - 1].sample
    let b = sites[i].sample
    let mut status = sites[i].link
    let mut coriolis = None
    let mut integral = None
    let mut eligible = 0
    let mut layers : Array[Json] = []
    if status == "local" {
      if a.lat.abs() < 5 ||
        a.lat.abs() >= 90 ||
        b.lat.abs() < 5 ||
        b.lat.abs() >= 90 ||
        a.lat * b.lat <= 0 {
        status = "latitude"
      } else if stations[i - 1] is Some(x) && stations[i] is Some(y) {
        let (bins, sv, n, f) = leg_transport(x, y, reference, edges)
        coriolis = Some(f)
        integral = sv
        layers = bins
        eligible = n
        if sv is Some(value) {
          complete += 1
          sum += value
          status = "complete"
        } else {
          status = "coverage"
        }
      } else {
        status = "no_data"
      }
    }
    out.push({
      "kind": "transport_leg",
      "from_station": Json(i - 1),
      "to_station": Json(i),
      "first_wmo": Json(a.wmo),
      "second_wmo": Json(b.wmo),
      "first_cycle": Json(a.cycle),
      "second_cycle": Json(b.cycle),
      "time_offset_h": number(sites[i].offset_h),
      "leg_km": number(sites[i].leg_km),
      "reference_dbar": Json(reference),
      "coriolis_s_inv": number(coriolis),
      "status": Json(status),
      "eligible_layers": Json(eligible),
      "layers": Json::array(layers),
      "left_relative_sv": number(integral),
    })
  }
  let status = if complete != sites.length() - 1 {
    "incomplete"
  } else if last - first > 1 {
    "time_span"
  } else if repeated {
    "repeated_float"
  } else {
    "complete"
  }
  out[0] = {
    "kind": "transport_summary",
    "reference_dbar": Json(reference),
    "bounds_dbar": Json(edges),
    "legs": Json(sites.length() - 1),
    "complete_legs": Json(complete),
    "time_span_h": Json((last - first) * 24),
    "status": Json(status),
    "left_relative_sv": number(
      if status == "complete" {
        Some(sum)
      } else {
        None
      },
    ),
  }
  out
}
