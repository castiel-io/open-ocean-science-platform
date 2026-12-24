///|
/// Air kinetic power per swept area at measurement height. Average the
/// results for equal-weight samples, never the speed before cubing.
pub fn wind_density(speed_m_s : Double, air_kg_m3~ : Double = 1.225) -> Double? {
  guard speed_m_s >= 0 && speed_m_s < 99 && air_kg_m3 >= 0.5 && air_kg_m3 <= 2.0 else {
    return None
  }
  Some(0.5 * air_kg_m3 * speed_m_s * speed_m_s * speed_m_s)
}

///|
/// Non-directional WPM variance density. Sum energy times group velocity
/// by physical frequency band. Omit depth only for a deep-water estimate.
pub fn wave_power(spectrum : Array[Double?], depth_m? : Double) -> Double? {
  guard spectrum.length() == 47 else { return None }
  let mut total = 0.0
  for i in 1..<47 {
    guard spectrum[i] is Some(v) && v >= 0 && v < 999 else { return None }
    let (hz, width) = wpm_band(i)
    let cg = match depth_m {
      None => 9.80665 / (12.566370614359172 * hz)
      Some(d) => {
        guard @waves.solve(1.0 / hz, d, 0) is Some(wave) else { return None }
        wave.group_m_s
      }
    }
    total += v * width * cg
  }
  Some(total * 1025 * 9.80665)
}

///|
priv struct Power {
  mut count : Int32
  mut sum : Double
  mut maximum : Double
  mut at : String
  rows : Array[Json]
}

///|
fn Power::new() -> Power {
  { count: 0, sum: 0, maximum: 0, at: "", rows: [], }
}

///|
fn Power::record(
  self : Power,
  utc : String,
  sample : Double?,
  detail : Bool,
) -> Unit {
  if sample is Some(value) {
    if self.count == 0 || value > self.maximum {
      self.maximum = value
      self.at = utc
    }
    self.count += 1
    self.sum += value
  }
  if detail {
    self.rows.push({ "utc": Json(utc), "power": number(sample) })
  }
}

///|
fn Power::finish(
  self : Power,
  name : String,
  unit : String,
  records : Int32,
) -> Array[Json] {
  let out : Array[Json] = [
    {
      "kind": Json(name),
      "unit": Json(unit),
      "records": Json(records),
      "valid": Json(self.count),
      "mean": if self.count > 0 {
        Json(self.sum / self.count.to_double())
      } else {
        Json::null()
      },
      "max": if self.count > 0 {
        Json(self.maximum)
      } else {
        Json::null()
      },
      "max_utc": if self.count > 0 {
        Json(self.at)
      } else {
        Json::null()
      },
    },
  ]
  out.append(self.rows)
  out
}
