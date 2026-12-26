///|
/// A screened observation, with the original zero-based source index.
pub(all) struct Sample {
  index : Int32
  depth_m : Double
  oxygen_mg_l : Double
}

///|
/// First and last refer to observations strictly below the threshold.
/// A missing crossing leaves both that boundary and the thickness unknown.
pub(all) struct HypoxicLayer {
  first : Sample
  last : Sample
  minimum : Sample
  top_m : Double?
  bottom_m : Double?
  thickness_m : Double?
}

///|
pub(all) struct Coverage {
  first : Sample
  last : Sample
  count : Int32
  minimum : Sample
  layers : Array[HypoxicLayer]
}

///|
fn crossing(a : Sample, b : Sample, threshold : Double) -> Double {
  let fraction = (threshold - a.oxygen_mg_l) / (b.oxygen_mg_l - a.oxygen_mg_l)
  a.depth_m + fraction * (b.depth_m - a.depth_m)
}

///|
fn summarize(run : Array[Sample], threshold : Double) -> Coverage {
  let layers = []
  let mut minimum = run[0]
  let mut i = 0
  while i < run.length() {
    if run[i].oxygen_mg_l >= threshold {
      if run[i].oxygen_mg_l < minimum.oxygen_mg_l {
        minimum = run[i]
      }
      i += 1
      continue
    }
    let start = i
    let mut lowest = run[i]
    while i < run.length() && run[i].oxygen_mg_l < threshold {
      if run[i].oxygen_mg_l < lowest.oxygen_mg_l {
        lowest = run[i]
      }
      i += 1
    }
    if lowest.oxygen_mg_l < minimum.oxygen_mg_l {
      minimum = lowest
    }
    let top_m = if start > 0 {
      Some(crossing(run[start - 1], run[start], threshold))
    } else {
      None
    }
    let bottom_m = if i < run.length() {
      Some(crossing(run[i - 1], run[i], threshold))
    } else {
      None
    }
    let thickness_m = match (top_m, bottom_m) {
      (Some(top), Some(bottom)) => Some(bottom - top)
      _ => None
    }
    layers.push({
      first: run[start],
      last: run[i - 1],
      minimum: lowest,
      top_m,
      bottom_m,
      thickness_m,
    })
  }
  {
    first: run[0],
    last: run[run.length() - 1],
    count: run.length(),
    minimum,
    layers,
  }
}

///|
/// Split at explicit rejections (None) and excessive depth intervals.
/// Empty coverage means no usable observations. Invalid input fails the
/// whole cast, including reversals across a gap.
pub fn hypoxia(
  samples : Array[Sample?],
  threshold_mg_l~ : Double = 2.0,
  max_gap_m~ : Double = 60.0,
) -> Array[Coverage]? {
  guard threshold_mg_l > 0 &&
    threshold_mg_l <= 20 &&
    max_gap_m > 0 &&
    !max_gap_m.is_inf() else {
    return None
  }
  let result = []
  let run = []
  let mut index = -1
  let mut depth = -1.0
  fn flush() -> Unit {
    if !run.is_empty() {
      result.push(summarize(run, threshold_mg_l))
      run.clear()
    }
  }
  for item in samples {
    guard item is Some(s) else {
      flush()
      continue
    }
    guard s.index > index &&
      s.depth_m >= 0 &&
      !s.depth_m.is_inf() &&
      s.depth_m > depth &&
      s.oxygen_mg_l >= 0 &&
      !s.oxygen_mg_l.is_inf() else {
      return None
    }
    if s.depth_m - depth > max_gap_m {
      flush()
    }
    index = s.index
    depth = s.depth_m
    run.push(s)
  }
  flush()
  Some(result)
}
