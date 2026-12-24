///|
priv struct Metric {
  mut n : Int32
  mut total : Double
  mut peak : Double
  mut peak_utc : String
}

///|
fn Metric::new() -> Metric {
  { n: 0, total: 0, peak: 0, peak_utc: "", }
}

///|
fn Metric::add(
  self : Metric,
  raw : StringView,
  utc : String,
  zero : Bool,
) -> Double? raise {
  let x = decimal(raw)
  if x == 99 {
    return None
  }
  guard (x > 0 || (zero && x == 0)) && x < 99 else {
    fail("Invalid NDBC wave measurement.")
  }
  if self.n == 0 || x > self.peak {
    self.peak = x
    self.peak_utc = utc
  }
  self.n += 1
  self.total += x
  Some(x)
}

///|
fn Metric::report(self : Metric) -> Json {
  if self.n == 0 {
    {
      "count": 0,
      "mean": Json::null(),
      "max": Json::null(),
      "max_utc": Json::null(),
    }
  } else {
    {
      "count": Json(self.n),
      "mean": Json(self.total / self.n.to_double()),
      "max": Json(self.peak),
      "max_utc": Json(self.peak_utc),
    }
  }
}

///|
fn words(s : StringView) -> Array[StringView] {
  s.split(" ").filter(fn(t) { !t.is_empty() }).to_array()
}

///|
/// Historical NDBC standard meteorological files, modern 18-column layout.
/// WVHT is significant height. No conversion to regular-wave power is made.
/// Summaries use arithmetic means of available samples, independently per
/// field. The direction is the origin of the dominant waves in degrees true.
fn ndbc(
  s : StringView,
  detail : Bool,
  power~ : Bool = false,
  capture~ : ((Int32, String, Double?) -> Unit)? = None,
) -> Array[Json] raise {
  let rows = [Json::null()]
  let resource = Power::new()
  let hs = Metric::new()
  let dp = Metric::new()
  let ap = Metric::new()
  let mut count = 0
  let mut last = -1
  let mut directions = 0
  let mut first_utc = ""
  let mut last_utc = ""
  let data = s.replace_all(old="\t", new=" ")
  let mut i = -1
  for line in data.split("\n") {
    i += 1
    guard line.length() <= 1024 else { fail("NDBC row too long.") }
    let fields = words(line.trim())
    if i == 0 {
      guard fields ==
        words(
          "#YY MM DD hh mm WDIR WSPD GST WVHT DPD APD MWD PRES ATMP WTMP DEWP VIS TIDE",
        ) else {
        fail("Expected the 18-column NDBC stdmet header.")
      }
      continue
    }
    if i == 1 {
      guard fields ==
        words(
          "#yr mo dy hr mn degT m/s m/s m sec sec degT hPa degC degC degC mi ft",
        ) else {
        fail("Unexpected NDBC units.")
      }
      continue
    }
    guard fields.length() == 18 && count < 100000 else {
      fail("Invalid stdmet row count or shape.")
    }
    let utc = "\{fields[0]}-\{fields[1]}-\{fields[2]} \{fields[3]}:\{fields[4]}"
    let tick = minute(utc)
    guard tick > last else { fail("NDBC times must increase.") }
    last = tick
    if count == 0 {
      first_utc = utc
    }
    last_utc = utc
    count += 1
    if power {
      let u = decimal(fields[6])
      guard u >= 0 && u <= 99 else { fail("Invalid wind speed.") }
      resource.record(utc, wind_density(u), detail)
      continue
    }
    let height = hs.add(fields[8], utc, true)
    let dominant = dp.add(fields[9], utc, false)
    let average = ap.add(fields[10], utc, false)
    let direction = digits(fields[11])
    guard direction <= 360 || direction == 999 else {
      fail("Invalid NDBC wave direction.")
    }
    if capture is Some(record) {
      record(tick, utc, height)
    }
    if direction != 999 {
      directions += 1
    }
    if detail {
      rows.push({
        "kind": "wave",
        "utc": Json(utc),
        "wvht_m": number(height),
        "dpd_s": number(dominant),
        "apd_s": number(average),
        "mwd_deg": if direction == 999 {
          Json::null()
        } else {
          Json(direction)
        },
      })
    }
  }
  guard count > 0 else { fail("Empty stdmet file.") }
  if power {
    return resource.finish("wind_power", "W/m2", count)
  }
  rows[0] = {
    "kind": "waves",
    "source": "ndbc",
    "count": Json(count),
    "start_utc": Json(first_utc),
    "end_utc": Json(last_utc),
    "wvht_m": hs.report(),
    "dpd_s": dp.report(),
    "apd_s": ap.report(),
    "mwd_count": Json(directions),
  }
  rows
}

///|
/// The regular-wave CSV is a separate input format for specified wave cases.
fn wave_records(text : String, detail : Bool) -> Array[Json] raise {
  let s = text.trim()
  if s.has_prefix("#YY") {
    return ndbc(s, detail)
  }
  let rows = [Json::null()]
  let mut count = 0
  let mut flux = 0.0
  let mut i = -1
  for line in s.split("\n") {
    i += 1
    if i == 0 {
      guard line.trim() == "period_s,depth_m,height_m" else {
        fail("Expected stdmet or period_s,depth_m,height_m.")
      }
      continue
    }
    guard i <= 100000 &&
      line.length() <= 256 &&
      line.split(",").to_array() is [t, h, a] else {
      fail("Invalid regular wave case.")
    }
    let period = @string.parse_double(t.trim())
    let depth = @string.parse_double(h.trim())
    let height = @string.parse_double(a.trim())
    guard @waves.solve(period, depth, height) is Some(w) else {
      fail("Regular wave outside the supported limits.")
    }
    count += 1
    flux += w.flux_w_m
    if detail {
      let ratio = depth / w.wavelength_m
      let regime = if ratio < 0.05 {
        "shallow"
      } else if ratio > 0.5 {
        "deep"
      } else {
        "intermediate"
      }
      rows.push({
        "kind": "regular_wave",
        "period_s": Json(period),
        "depth_m": Json(depth),
        "height_m": Json(height),
        "wavelength_m": Json(w.wavelength_m),
        "phase_m_s": Json(w.phase_m_s),
        "group_m_s": Json(w.group_m_s),
        "energy_j_m2": Json(w.energy_j_m2),
        "flux_w_m": Json(w.flux_w_m),
        "regime": Json(regime),
      })
    }
  }
  guard count > 0 else { fail("Empty regular wave file.") }
  rows[0] = {
    "kind": "waves",
    "source": "regular",
    "count": Json(count),
    "mean_flux_w_m": Json(flux / count.to_double()),
  }
  rows
}
