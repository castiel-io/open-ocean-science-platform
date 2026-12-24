///|
/// WPM frequency centers and bin widths in Hz, numbered from zero.
/// https://www.ndbc.noaa.gov/faq/wavespectra.shtml
fn wpm_band(i : Int32) -> (Double, Double) {
  if i == 0 {
    return (0.02, 0)
  }
  if i <= 13 {
    return ((325 + 50 * (i - 1)).to_double() / 10000, 0.005)
  }
  if i <= 39 {
    return ((10 + i - 14).to_double() / 100, 0.01)
  }
  ((365 + 20 * (i - 40)).to_double() / 1000, 0.02)
}

///|
priv struct SpectralMoments {
  m0 : Double
  m1 : Double
  m2 : Double
  hm0 : Double
  tm01 : Double?
  tm02 : Double?
  peak_hz : Double?
  peaks_hz : Array[Double]
}

///|
/// The 0.02 Hz channel measures noise. A missing physical band invalidates
/// the entire spectrum. Do not renormalize a partially observed spectrum.
fn wave_moments(values : Array[Double?]) -> SpectralMoments? {
  guard values.length() == 47 else { return None }
  let mut m0 = 0.0
  let mut m1 = 0.0
  let mut m2 = 0.0
  let peaks = []
  let mut largest = 0.0
  for i in 1..<47 {
    guard values[i] is Some(v) && v >= 0 && v < 999 else { return None }
    let (hz, width) = wpm_band(i)
    let energy = v * width
    m0 += energy
    m1 += hz * energy
    m2 += hz * hz * energy
    if v > largest {
      largest = v
      peaks.clear()
    }
    if v == largest && v > 0 {
      peaks.push(hz)
    }
  }
  Some({
    m0,
    m1,
    m2,
    hm0: m0.sqrt() * 4,
    tm01: if m1 > 0 {
      Some(m0 / m1)
    } else {
      None
    },
    tm02: if m2 > 0 {
      Some((m0 / m2).sqrt())
    } else {
      None
    },
    peak_hz: if peaks is [hz] {
      Some(hz)
    } else {
      None
    },
    peaks_hz: peaks,
  })
}

///|
fn wpm_header(fields : Array[StringView]) -> Unit raise {
  guard fields.length() == 52 &&
    fields[:5].to_owned() == words("#YY MM DD hh mm") else {
    fail("Expected the NDBC 47-band WPM header.")
  }
  for i in 0..<47 {
    let raw = fields[i + 5]
    let hz = if raw.has_prefix(".") {
      decimal(("0" + raw.to_owned())[:])
    } else {
      decimal(raw)
    }
    let (expected, _) = wpm_band(i)
    guard (hz - expected).abs() < 1.0e-9 else {
      fail("Unexpected WPM frequency.")
    }
  }
}

///|
fn spectral_records(
  text : String,
  detail : Bool,
  power~ : Bool = false,
) -> Array[Json] raise {
  let resource = Power::new()
  let rows = [Json::null()]
  let mut header = false
  let mut previous = -1
  let mut count = 0
  let mut valid = 0
  let mut total = 0.0
  let mut highest = None
  let mut time = Json::null()
  let data = text.trim().replace_all(old="\t", new=" ")
  for line in data.split("\n") {
    guard line.length() <= 2048 else { fail("Spectrum row too long.") }
    let fields = words(line.trim())
    if !header {
      wpm_header(fields)
      header = true
      continue
    }
    guard count < 50000 && fields.length() == 52 else {
      fail("Invalid spectrum shape or count.")
    }
    let utc = "\{fields[0]}-\{fields[1]}-\{fields[2]} \{fields[3]}:\{fields[4]}"
    let tick = minute(utc)
    guard tick > previous else { fail("Spectrum timestamps must increase.") }
    previous = tick
    count += 1
    let density = []
    for i in 5..<52 {
      let v = decimal(fields[i])
      guard v >= 0 && v <= 999 else { fail("Invalid spectral density.") }
      density.push(if v == 999 { None } else { Some(v) })
    }
    if power {
      resource.record(utc, wave_power(density), detail)
      continue
    }
    let metrics = wave_moments(density)
    if metrics is Some(s) {
      valid += 1
      total += s.hm0
      if highest is None || s.hm0 > highest.unwrap() {
        highest = Some(s.hm0)
        time = Json(utc)
      }
    }
    if detail {
      let row : Json = match metrics {
        None => Json::null()
        Some(s) =>
          {
            "m0_m2": Json(s.m0),
            "m1_m2_hz": Json(s.m1),
            "m2_m2_hz2": Json(s.m2),
            "hm0_m": Json(s.hm0),
            "tm01_s": number(s.tm01),
            "tm02_s": number(s.tm02),
            "peak_hz": number(s.peak_hz),
            "peaks_hz": Json(s.peaks_hz),
            "tp_s": number(s.peak_hz.map(hz => 1.0 / hz)),
          }
      }
      rows.push({ "kind": "wave_spectrum", "utc": Json(utc), "metrics": row })
    }
  }
  guard count > 0 else { fail("No wave spectra.") }
  if power {
    return resource.finish("wave_power", "W/m", count)
  }
  rows[0] = {
    "kind": "wave_spectra",
    "records": Json(count),
    "complete": Json(valid),
    "incomplete": Json(count - valid),
    "mean_hm0_m": number(
      if valid > 0 {
        Some(total / valid.to_double())
      } else {
        None
      },
    ),
    "max_hm0_m": number(highest),
    "max_utc": time,
  }
  rows
}
