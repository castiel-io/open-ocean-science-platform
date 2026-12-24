///|
/// Read uncompressed text. The first row is a summary. Detail adds one row
/// per prediction, sea state, wave case or paired season, in input order.
/// - tide-selection: choose the model on a separate validation week before a four-week test.
/// - constituents: one station, seven vs twelve terms on common hours.
/// - backtest: one hourly_height JSON per station, independent windows.
/// - tides: CO-OPS hourly_height, then hourly predictions (JSON).
/// - wind-power: NDBC stdmet wind power density at sensor height.
/// - wave-power: deep-water flux from NDBC WPM spectra.
/// - wave-spectrum: NDBC historical WPM non-directional spectral density.
/// - wave-events: NDBC stdmet, half-hourly or more frequent wave reports.
/// - waves: NDBC historical stdmet text or period_s,depth_m,height_m CSV.
/// - enso: CPC ONI v6 page, then RONI v6 page (HTML).
/// - sst-trend, marine-heatwaves or marine-extremes: 30-year daily reference and subsequent daily SST CSV.
/// - heat: annual 0–700 m and 0–2000 m basin heat tables, in that order.
/// Invalid required fields fail the entire batch.
pub fn analyze(
  kind : String,
  texts : Array[String],
  detail : Bool,
) -> Array[Json] raise {
  for s in texts {
    guard s.length() > 0 && s.length() <= 8388608 else {
      fail("Expected nonempty text up to 8388608 code units per file.")
    }
  }
  match (kind, texts) {
    ("wind-power", [s]) => ndbc(s.trim(), detail, power=true)
    ("wave-power", [s]) => spectral_records(s, detail, power=true)
    ("waves", [s]) => wave_records(s, detail)
    ("wave-spectrum", [s]) => spectral_records(s, detail)
    ("wave-events", [s]) => wave_events(s, detail)
    ("tides", [observed, predicted]) =>
      tide_records(observed, predicted, detail)
    ("enso", [oni, roni]) => season_records(oni, roni, detail)
    ("marine-heatwaves", [base, study]) => marine_events(base, study, detail)
    ("marine-extremes", [base, study]) => marine_extremes(base, study, detail)
    ("sst-trend", [base, study]) => sst_trend(base, study, detail)
    ("heat", [upper, full]) => heat_records(upper, full, detail)
    ("constituents", [s]) => compare_terms(s, detail)
    ("tide-selection", [s]) => select_terms(s, detail)
    ("backtest", files) => backtest(files, detail)
    _ => fail("Unknown series or wrong number of files.")
  }
}

///|
fn digits(s : StringView) -> Int32 raise {
  guard s.length() > 0 && s.length() <= 8 else { fail("Invalid integer.") }
  let mut n = 0
  for i in 0..<s.length() {
    let v = s[i].to_int() - 48
    guard v >= 0 && v <= 9 else { fail("Expected decimal digits.") }
    n = n * 10 + v
  }
  n
}

///|
/// Whole minutes since the start of year 1, for the supported UTC range.
fn minute(s : String) -> Int32 raise {
  guard s.length() == 16 &&
    s[4] == '-' &&
    s[7] == '-' &&
    s[10] == ' ' &&
    s[13] == ':' else {
    fail("Expected YYYY-MM-DD HH:mm.")
  }
  let year = digits(s[:4])
  let month = digits(s[5:7])
  let day = digits(s[8:10])
  let hour = digits(s[11:13])
  let mm = digits(s[14:])
  guard year >= 1800 &&
    year <= 3000 &&
    month >= 1 &&
    month <= 12 &&
    hour < 24 &&
    mm < 60 else {
    fail("Invalid UTC date or time.")
  }
  let leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
  let lengths = [
    31,
    if leap {
      29
    } else {
      28
    },
    31,
    30,
    31,
    30,
    31,
    31,
    30,
    31,
    30,
    31,
  ]
  guard day >= 1 && day <= lengths[month - 1] else { fail("Invalid day.") }
  let y = year - 1
  let mut days = 365 * y + y / 4 - y / 100 + y / 400 + day - 1
  for i in 0..<(month - 1) {
    days += lengths[i]
  }
  (days * 24 + hour) * 60 + mm
}

///|
fn decimal(s : StringView) -> Double raise {
  let x = s.strip_prefix("-").unwrap_or(s)
  match x.split_once(".") {
    Some((a, b)) => {
      ignore(digits(a))
      ignore(digits(b))
    }
    None => ignore(digits(x))
  }
  @string.parse_double(s)
}

///|
fn number(v : Double?) -> Json {
  match v {
    Some(n) => Json(n)
    None => Json::null()
  }
}
