///|
pub(all) struct Epoch {
  decimal_year : Double
  level_mm : Double?
}

///|
fn decimal(s : StringView) -> Double raise {
  let body = s.strip_prefix("-").unwrap_or(s)
  guard body.length() > 0 && body.length() <= 22 else {
    fail("Invalid number.")
  }
  let mut dot = false
  for i in 0..<body.length() {
    if body[i] == '.' && i > 0 && i + 1 < body.length() && !dot {
      dot = true
    } else if body[i] < '0' || body[i] > '9' {
      fail("Expected a decimal number.")
    }
  }
  @string.parse_double(s)
}

///|
/// Decode the annual-signal-removed NOAA LSA global reference-mission CSV
/// or a two-column decimal_year,gmsl_mm series. Empty cells are missing.
/// Simultaneous missions contribute a single arithmetic mean per epoch.
pub fn parse(text : String) -> Array[Epoch] raise {
  guard text.length() <= 8388608 else { fail("Table too large.") }
  let out : Array[Epoch] = []
  let mut width = 0
  let mut global = false
  let mut last = 0.0
  for raw in text.trim().split("\n") {
    let line = raw.trim()
    guard line.length() <= 1024 else { fail("Overlong sea level row.") }
    if width == 0 {
      if line.has_prefix("#") {
        if line.has_prefix("#title") {
          guard line ==
            "#title = mean sea level anomaly global ocean (Annual signals removed)" else {
            fail("Expected NOAA global anomalies with annual signals removed.")
          }
          global = true
        }
        continue
      }
      width = if line == "decimal_year,gmsl_mm" {
        2
      } else if global &&
        line == "year,TOPEX/Poseidon,Jason-1,Jason-2,Jason-3,Sentinel-6MF" {
        6
      } else {
        fail("Expected NOAA global reference missions or decimal_year,gmsl_mm.")
      }
      continue
    }
    let cells = line.split(",").to_array()
    guard cells.length() == width && out.length() < 100000 else {
      fail("Unexpected column count or too many epochs.")
    }
    let t = decimal(cells[0].trim())
    guard t >= 1800 && t < 3001 && t > last else {
      fail("Expected increasing decimal years in 1800..3000.")
    }
    last = t
    let mut total = 0.0
    let mut count = 0
    for i in 1..<width {
      let s = cells[i].trim()
      if !s.is_empty() {
        let y = decimal(s)
        guard y.abs() < 1000 else {
          fail("Expected a global anomaly in millimetres.")
        }
        total += y
        count += 1
      }
    }
    out.push({
      decimal_year: t,
      level_mm: if count > 0 {
        Some(total / count.to_double())
      } else {
        None
      },
    })
  }
  guard !out.is_empty() else { fail("No sea level epochs.") }
  out
}

///|
fn fit(years : Array[Double], values : Array[Double]) -> (Json, Json) {
  if years.length() < 3 {
    return (Json::null(), Json::null())
  }
  let n = years.length().to_double()
  let center = years.fold(init=0.0, fn(a, b) { a + b }) / n
  let mean = values.fold(init=0.0, fn(a, b) { a + b }) / n
  let mut xx = 0.0
  let mut xy = 0.0
  let mut xxx = 0.0
  for i, year in years {
    let x = year - center
    xx += x * x
    xy += x * (values[i] - mean)
    xxx += x * x * x
  }
  let trend = Json(xy / xx)
  if n < 10 {
    return (trend, Json::null())
  }
  // Orthogonalize x² against both intercept and year, including for
  // gapped records. Acceleration is twice the quadratic coefficient.
  let mut qq = 0.0
  let mut qy = 0.0
  for i, year in years {
    let x = year - center
    let q = x * x - xx / n - x * xxx / xx
    qq += q * q
    qy += q * (values[i] - mean)
  }
  (trend, Json(2.0 * qy / qq))
}

///|
/// Group epochs into twelve equal fractions of each decimal year. Require
/// all bins for a year, and every year of the selected reference interval.
/// Slopes and curvature describe the record, without extrapolation.
pub fn estimate(
  epochs : Array[Epoch],
  first~ : Int32 = 1993,
  last~ : Int32 = 2012,
  detail~ : Bool = false,
) -> Array[Json] raise {
  guard epochs.length() > 0 &&
    epochs.length() <= 100000 &&
    first >= 1800 &&
    first <= last &&
    last <= 3000 else {
    fail("Invalid series or reference years.")
  }
  let mut previous = 0.0
  for p in epochs {
    guard p.decimal_year >= 1800 &&
      p.decimal_year < 3001 &&
      p.decimal_year > previous &&
      (p.level_mm is None || (p.level_mm is Some(v) && v.abs() < 1000)) else {
      fail("Expected ordered epochs and finite anomalies in mm.")
    }
    previous = p.decimal_year
  }
  let start = epochs[0].decimal_year.to_int()
  let years = previous.to_int() - start + 1
  guard first >= start && last < start + years else {
    fail("Reference outside series.")
  }
  let count = Array::make(12 * years, 0)
  let sum = Array::make(12 * years, 0.0)
  let mut used = 0
  for p in epochs {
    if p.level_mm is Some(v) {
      let i = (p.decimal_year * 12).to_int() - 12 * start
      sum[i] += v
      count[i] += 1
      used += 1
    }
  }
  let xs = []
  let ys = []
  let bins = []
  let valid = []
  let mut base = 0.0
  for i in 0..<years {
    let year = start + i
    let mut total = 0.0
    let mut n = 0
    let mut observations = 0
    for k in 0..<12 {
      let j = i * 12 + k
      if count[j] > 0 {
        observations += count[j]
        total += sum[j] / count[j].to_double()
        n += 1
      }
    }
    bins.push(n)
    valid.push(observations)
    if year >= first && year <= last {
      guard n == 12 else { fail("Incomplete reference year \{year}.") }
      base += total / 12
    }
    if n == 12 {
      xs.push(year.to_double())
      ys.push(total / 12)
    }
  }
  base /= (last - first + 1).to_double()
  let (slope, acceleration) = fit(xs, ys)
  let out : Array[Json] = [
    {
      "kind": "sea_level",
      "epochs": Json(epochs.length()),
      "valid_epochs": Json(used),
      "start_year": Json(start),
      "end_year": Json(start + years - 1),
      "baseline_start": Json(first),
      "baseline_end": Json(last),
      "baseline_mm": Json(base),
      "complete_years": Json(xs.length()),
      "first_complete_year": Json(xs[0]),
      "last_complete_year": Json(xs[xs.length() - 1]),
      "change_mm": if ys.length() > 1 {
        Json(ys[ys.length() - 1] - ys[0])
      } else {
        Json::null()
      },
      "linear_mm_per_year": slope,
      "quadratic_acceleration_mm_per_year2": acceleration,
    },
  ]
  if detail {
    let mut k = 0
    for i in 0..<years {
      let complete = bins[i] == 12
      out.push({
        "kind": "sea_level_year",
        "year": Json(start + i),
        "covered_bins": Json(bins[i]),
        "valid_epochs": Json(valid[i]),
        "level_mm": if complete {
          Json(ys[k])
        } else {
          Json::null()
        },
        "anomaly_mm": if complete {
          Json(ys[k] - base)
        } else {
          Json::null()
        },
      })
      if complete {
        k += 1
      }
    }
  }
  out
}
