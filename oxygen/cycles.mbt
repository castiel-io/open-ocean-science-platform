///|
pub(all) struct Cast {
  wmo : String
  cycle : Int32
  direction : String
  juld : Double
  lon : Double
  lat : Double
  samples : Array[PairedSample?]
}

///|
/// Source indices bracket the estimate, or coincide at an observation.
pub(all) struct Estimate {
  upper : Int32
  lower : Int32
  oxygen_mg_l : Double
  ct_c : Double
  sigma0_kg_m3 : Double
}

///|
pub(all) struct Match {
  depth_m : Double
  earlier : Estimate
  later : Estimate
}

///|
/// Coverage indices address rows within this span. Gradient indices refer
/// to the original cast. Compare only whole native intervals for gradients.
pub(all) struct CommonSpan {
  rows : Array[Match]
  earlier : Structure
  later : Structure
}

///|
pub(all) struct Changes {
  earlier_cycle : Int32
  later_cycle : Int32
  days : Double
  distance_km : Double
  common_m : Double
  mean_delta_mg_l : Double?
  spans : Array[CommonSpan]
}

///|
fn estimate(a : PairedSample, b : PairedSample, z : Double) -> Estimate {
  let f = (z - a.sample.depth_m) / (b.sample.depth_m - a.sample.depth_m)
  fn mix(x : Double, y : Double) -> Double {
    if z == b.sample.depth_m {
      y
    } else {
      x + f * (y - x)
    }
  }
  {
    upper: if z == b.sample.depth_m {
      b.sample.index
    } else {
      a.sample.index
    },
    lower: if z == a.sample.depth_m {
      a.sample.index
    } else {
      b.sample.index
    },
    oxygen_mg_l: mix(a.sample.oxygen_mg_l, b.sample.oxygen_mg_l),
    ct_c: mix(a.ct_c, b.ct_c),
    sigma0_kg_m3: mix(a.sigma0_kg_m3, b.sigma0_kg_m3),
  }
}

///|
fn on_span(rows : Array[Match], later : Bool, threshold : Double) -> Structure {
  let series : Array[Sample] = []
  let native : Array[PairedSample] = []
  for index, row in rows {
    let r = if later { row.later } else { row.earlier }
    let sample : Sample = {
      index,
      depth_m: row.depth_m,
      oxygen_mg_l: r.oxygen_mg_l,
    }
    series.push(sample)
    if r.upper == r.lower {
      native.push({
        sample: { ..sample, index: r.upper, },
        ct_c: r.ct_c,
        sigma0_kg_m3: r.sigma0_kg_m3,
      })
    }
  }
  gradients(summarize(series, threshold), native, 0, native.length(), threshold).unwrap()
}

///|
fn edges(
  c : Cast,
  gap : Double,
  threshold : Double,
) -> Array[(PairedSample, PairedSample)]? {
  guard structure(c.samples, max_gap_m=gap, threshold_mg_l=threshold) is Some(_) else {
    return None
  }
  let out = []
  let mut prev : PairedSample? = None
  for p in c.samples {
    if prev is Some(a) &&
      p is Some(b) &&
      b.sample.depth_m - a.sample.depth_m <= gap {
      out.push((a, b))
    }
    prev = p
  }
  Some(out)
}

///|
/// Intersect the piecewise-linear supports in one sweep. Integrate later
/// minus earlier over actual common metres, never over a gap. An empty
/// intersection is valid and has no mean. Invalid casts return None.
pub fn compare_cycles(
  first : Cast,
  second : Cast,
  threshold_mg_l~ : Double = 2.0,
  max_gap_m~ : Double = 60.0,
) -> Changes? {
  let (a, b) = if first.cycle < second.cycle {
    (first, second)
  } else {
    (second, first)
  }
  let center : @profiles.Near = { lon: a.lon, lat: a.lat, radius_km: 0, }
  let days = b.juld - a.juld
  guard a.wmo != "" &&
    a.wmo == b.wmo &&
    a.direction == b.direction &&
    (a.direction == "A" || a.direction == "D") &&
    a.cycle >= 0 &&
    a.cycle < b.cycle &&
    days > 0 &&
    !days.is_inf() &&
    center.distance_km(b.lon, b.lat) is Some(distance_km) &&
    edges(a, max_gap_m, threshold_mg_l) is Some(left) &&
    edges(b, max_gap_m, threshold_mg_l) is Some(right) else {
    return None
  }
  let spans = []
  let mut rows : Array[Match] = []
  let mut common_m = 0.0
  let mut integral = 0.0
  fn flush() -> Unit {
    if rows.is_empty() {
      return
    }
    spans.push({
      rows,
      earlier: on_span(rows, false, threshold_mg_l),
      later: on_span(rows, true, threshold_mg_l),
    })
    rows = []
  }
  let mut i = 0
  let mut j = 0
  while i < left.length() && j < right.length() {
    let (u, v) = left[i]
    let (x, y) = right[j]
    let top = @cmp.maximum(u.sample.depth_m, x.sample.depth_m)
    let bottom = @cmp.minimum(v.sample.depth_m, y.sample.depth_m)
    if bottom > top {
      if !rows.is_empty() && rows[rows.length() - 1].depth_m != top {
        flush()
      }
      if rows.is_empty() {
        rows.push({
          depth_m: top,
          earlier: estimate(u, v, top),
          later: estimate(x, y, top),
        })
      }
      let start = rows[rows.length() - 1]
      let stop : Match = {
        depth_m: bottom,
        earlier: estimate(u, v, bottom),
        later: estimate(x, y, bottom),
      }
      rows.push(stop)
      let dz = bottom - top
      common_m += dz
      integral += dz *
        0.5 *
        (
          start.later.oxygen_mg_l -
          start.earlier.oxygen_mg_l +
          (stop.later.oxygen_mg_l - stop.earlier.oxygen_mg_l)
        )
    }
    if v.sample.depth_m <= y.sample.depth_m {
      i += 1
    }
    if y.sample.depth_m <= v.sample.depth_m {
      j += 1
    }
  }
  flush()
  guard !integral.is_inf() && !integral.is_nan() else { return None }
  Some({
    earlier_cycle: a.cycle,
    later_cycle: b.cycle,
    days,
    distance_km,
    common_m,
    mean_delta_mg_l: if common_m > 0 {
      Some(integral / common_m)
    } else {
      None
    },
    spans,
  })
}
