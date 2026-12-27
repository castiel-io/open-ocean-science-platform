///|
/// Keep matched water properties on the oxygen sampling axis.
pub(all) struct PairedSample {
  sample : Sample
  ct_c : Double
  sigma0_kg_m3 : Double
}

///|
/// Strongest adjacent cooling (°C/m) or densification (kg/m⁴).
/// The midpoint and its interpolated oxygen are estimates. A positive
/// offset puts the observed oxygen minimum deeper than this midpoint.
pub(all) struct GradientPeak {
  upper_index : Int32
  lower_index : Int32
  top_m : Double
  bottom_m : Double
  mid_m : Double
  gradient : Double
  minimum_offset_m : Double
  oxygen_mg_l : Double
  hypoxic : Bool
}

///|
pub(all) struct Structure {
  coverage : Coverage
  thermocline : GradientPeak?
  pycnocline : GradientPeak?
}

///|
fn peak(
  a : Sample,
  b : Sample,
  gradient : Double,
  minimum : Sample,
  threshold : Double,
) -> GradientPeak {
  let mid_m = a.depth_m + (b.depth_m - a.depth_m) * 0.5
  let oxygen_mg_l = a.oxygen_mg_l * 0.5 + b.oxygen_mg_l * 0.5
  {
    upper_index: a.index,
    lower_index: b.index,
    top_m: a.depth_m,
    bottom_m: b.depth_m,
    mid_m,
    gradient,
    minimum_offset_m: minimum.depth_m - mid_m,
    oxygen_mg_l,
    hypoxic: oxygen_mg_l < threshold,
  }
}

///|
/// Use exactly the runs produced by hypoxia. A missing oxygen measurement
/// may skip source indices, but a rejected measurement must be passed as
/// None. No positive slope means no candidate. Equal peaks retain the first.
pub fn structure(
  samples : Array[PairedSample?],
  threshold_mg_l~ : Double = 2.0,
  max_gap_m~ : Double = 60.0,
) -> Array[Structure]? {
  let points : Array[Sample?] = []
  let pairs : Array[PairedSample] = []
  for item in samples {
    guard item is Some(p) else {
      points.push(None)
      continue
    }
    guard !p.ct_c.is_nan() &&
      !p.ct_c.is_inf() &&
      !p.sigma0_kg_m3.is_nan() &&
      !p.sigma0_kg_m3.is_inf() else {
      return None
    }
    points.push(Some(p.sample))
    pairs.push(p)
  }
  guard hypoxia(points, threshold_mg_l~, max_gap_m~) is Some(groups) else {
    return None
  }
  let result = []
  let mut start = 0
  for coverage in groups {
    let end = start + coverage.count
    guard gradients(coverage, pairs, start, end, threshold_mg_l) is Some(s) else {
      return None
    }
    result.push(s)
    start = end
  }
  Some(result)
}

///|
fn gradients(
  coverage : Coverage,
  pairs : Array[PairedSample],
  start : Int32,
  end : Int32,
  threshold_mg_l : Double,
) -> Structure? {
  let mut thermocline : GradientPeak? = None
  let mut pycnocline : GradientPeak? = None
  for i = start + 1; i < end; i = i + 1 {
    let a = pairs[i - 1]
    let b = pairs[i]
    let dz = b.sample.depth_m - a.sample.depth_m
    let cooling = (a.ct_c - b.ct_c) / dz
    let denser = (b.sigma0_kg_m3 - a.sigma0_kg_m3) / dz
    guard !cooling.is_inf() && !denser.is_inf() else { return None }
    if cooling > thermocline.map(p => p.gradient).unwrap_or(0.0) {
      thermocline = Some(
        peak(a.sample, b.sample, cooling, coverage.minimum, threshold_mg_l),
      )
    }
    if denser > pycnocline.map(p => p.gradient).unwrap_or(0.0) {
      pycnocline = Some(
        peak(a.sample, b.sample, denser, coverage.minimum, threshold_mg_l),
      )
    }
  }
  Some({ coverage, thermocline, pycnocline, })
}
