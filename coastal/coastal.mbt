///|
/// One-dimensional educational scenarios on a prescribed offshore-to-land
/// transect. No forecasts, inundation, wave breaking, or shoreline crossing.
pub(all) struct Station {
  distance_m : Double
  depth_m : Double
}

///|
pub(all) struct Arrival {
  elapsed_s : Double
  speed_m_s : Double
}

///|
pub(all) struct Setup {
  pressure_m : Double
  wind_m : Double
  total_m : Double
}

///|
fn valid(line : Array[Station]) -> Bool {
  guard line.length() >= 2 && line.length() <= 20000 && line[0].distance_m == 0 else {
    return false
  }
  for i, p in line {
    guard p.depth_m >= 1 &&
      p.depth_m <= 12000 &&
      p.distance_m <= 20000000 &&
      (i == 0 || p.distance_m - line[i - 1].distance_m >= 0.001) else {
      return false
    }
  }
  true
}

///|
/// Travel time for a long wave along a fixed path. Integrating 1/sqrt(gh)
/// through each linear segment gives 2 dx / (c0 + c1), including flat beds.
pub fn tsunami_travel(line : Array[Station]) -> Array[Arrival]? {
  guard valid(line) else { return None }
  let result = []
  let mut elapsed = 0.0
  let mut last = 0.0
  for i, p in line {
    let speed = (9.80665 * p.depth_m).sqrt()
    if i > 0 {
      elapsed += 2 * (p.distance_m - line[i - 1].distance_m) / (last + speed)
    }
    result.push({ elapsed_s: elapsed, speed_m_s: speed, })
    last = speed
  }
  Some(result)
}

///|
/// Inverse barometer plus a steady, depth-linearized wind balance.
/// The signed axial wind is positive toward the end of the transect.
/// Reject large perturbations even when their sum happens to cancel.
pub fn surge_setup(
  line : Array[Station],
  pressure_hpa : Double,
  reference_hpa : Double,
  wind_m_s : Double,
  drag : Double,
) -> Setup? {
  guard valid(line) &&
    pressure_hpa >= 800 &&
    pressure_hpa <= 1100 &&
    reference_hpa >= 800 &&
    reference_hpa <= 1100 &&
    wind_m_s.abs() <= 80 &&
    drag >= 0 &&
    drag <= 0.005 else {
    return None
  }
  let weight = 1025.0 * 9.80665
  let air = (reference_hpa - pressure_hpa) * 100 / weight
  let slope = 1.225 * drag * wind_m_s * wind_m_s.abs() / weight
  let mut wind = 0.0
  for i, p in line {
    if i > 0 {
      let a = line[i - 1]
      let dh = p.depth_m - a.depth_m
      let mean_inverse = if dh == 0 {
        1.0 / a.depth_m
      } else {
        @math.ln_1p(dh / a.depth_m) / dh
      }
      wind += slope * (p.distance_m - a.distance_m) * mean_inverse
    }
    guard air.abs() + wind.abs() <= 0.2 * p.depth_m else { return None }
  }
  Some({ pressure_m: air, wind_m: wind, total_m: air + wind, })
}
