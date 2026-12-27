///|
/// Chlorophyll a paired with an accepted oxygen observation by source index.
pub(all) struct Pigment {
  index : Int32
  mg_m3 : Double
  error_mg_m3 : Double
}

///|
pub(all) struct EcologicalSpan {
  structure : Structure
  peak : PairedSample
  pigment : Pigment
  integral_mg_m2 : Double?
  edge : Bool
}

///|
/// Intersect source indices without resampling. Rejections of either variable
/// interrupt the profile. Missing pigment slots alone are not rejections.
pub fn ecology(
  samples : Array[PairedSample?],
  pigments : Array[Pigment],
  rejected : Array[Int32],
  threshold_mg_l~ : Double = 2.0,
  max_gap_m~ : Double = 60.0,
) -> Array[EcologicalSpan]? {
  let matched : Array[PairedSample?] = []
  let rows = []
  let mut next = 0
  let mut skip = 0
  for i, index in rejected {
    guard index >= 0 && (i == 0 || index > rejected[i - 1]) else { return None }
  }
  let mut last = -1
  for item in samples {
    guard item is Some(p) else {
      matched.push(None)
      continue
    }
    let i = p.sample.index
    guard i > last else { return None }
    last = i
    if next == pigments.length() || pigments[next].index != i {
      continue
    }
    let c = pigments[next]
    guard c.mg_m3 >= 0 &&
      c.mg_m3 < 99999 &&
      c.error_mg_m3 >= 0 &&
      c.error_mg_m3 < 99999 else {
      return None
    }
    while skip < rejected.length() && rejected[skip] < i {
      matched.push(None)
      skip += 1
    }
    guard skip == rejected.length() || rejected[skip] != i else { return None }
    matched.push(Some(p))
    rows.push(p)
    next += 1
  }
  guard next == pigments.length() &&
    structure(matched, threshold_mg_l~, max_gap_m~) is Some(groups) else {
    return None
  }
  let mut start = 0
  let spans = []
  for group in groups {
    let end = start + group.coverage.count
    let mut best = start
    let mut area = 0.0
    for i = start + 1; i < end; i = i + 1 {
      if pigments[i].mg_m3 > pigments[best].mg_m3 {
        best = i
      }
      area += (rows[i].sample.depth_m - rows[i - 1].sample.depth_m) *
        (pigments[i].mg_m3 + pigments[i - 1].mg_m3) *
        0.5
    }
    guard !area.is_inf() else { return None }
    spans.push({
      structure: group,
      peak: rows[best],
      pigment: pigments[best],
      integral_mg_m2: if end > start + 1 {
        Some(area)
      } else {
        None
      },
      edge: best == start || best == end - 1,
    })
    start = end
  }
  Some(spans)
}
