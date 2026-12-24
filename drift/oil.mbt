///|
/// Shared point release. All scenarios use caller-supplied physical
/// assumptions for teaching, without operational calibration.
pub(all) struct Release {
  start : @currents.Position
  time_s : Double
  run : @currents.Run
}

///|
/// Wind is a vector pointing towards the displacement, not a
/// meteorological wind-from angle. Rates are per hour.
pub(all) struct Oil {
  mass_kg : Double
  wind : @currents.Vector
  windage : Double
  evaporation_h : Double
  entrainment_h : Double
}

///|
pub struct Budget {
  surface_kg : Double
  evaporated_kg : Double
  entrained_kg : Double
}

///|
pub struct Slick {
  track : @currents.Track
  budgets : Array[Budget]
}

///|
/// Trajectory of a surface parcel with two competing first-order losses.
/// No shoreline, oil-specific chemistry, or transport after entrainment.
pub fn oil(
  field : @currents.Field,
  source : Release,
  settings : Oil,
) -> Slick raise {
  let { mass_kg, wind, windage, evaporation_h, entrainment_h, } = settings
  guard mass_kg >= 1.0e-9 &&
    mass_kg <= 1.0e12 &&
    wind.east_m_s.abs() <= 100 &&
    wind.north_m_s.abs() <= 100 &&
    windage >= 0 &&
    windage <= 0.1 &&
    evaporation_h >= 0 &&
    evaporation_h <= 10 &&
    entrainment_h >= 0 &&
    entrainment_h <= 10 else {
    fail("Invalid oil parameters.")
  }
  let slip : @currents.Vector = {
    east_m_s: wind.east_m_s * windage,
    north_m_s: wind.north_m_s * windage,
  }
  let track = field.trace(source.start, source.time_s, source.run, slip~)
  let k = evaporation_h + entrainment_h
  let budgets = Array::makei(track.points.length(), i => {
    let t = i.to_double() * source.run.dt_s / 3600
    let lost = mass_kg * -@math.expm1(-k * t)
    let evaporated_kg = if k == 0 { 0.0 } else { lost * (evaporation_h / k) }
    Budget::{
      surface_kg: mass_kg * @math.exp(-k * t),
      evaporated_kg,
      entrained_kg: lost - evaporated_kg,
    }
  })
  { track, budgets, }
}
