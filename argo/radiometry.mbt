///|
priv struct SyntheticHeader {
  slots : Int32
  wmo : String
  cycle : Int32
  direction : String
  lat : Double
  lon : Double
  juld : Double
  time_qc : Int32
  chla_mode : String?
}

///|
fn synthetic_header(
  f : File,
  data : Bytes,
  required : Array[String],
) -> SyntheticHeader raise {
  guard f.sizes.get("N_PROF") == Some(1) &&
    f.sizes.get("N_LEVELS") is Some(slots) &&
    slots > 0 &&
    slots <= 10000 &&
    f.sizes.get("N_PARAM") is Some(n) &&
    n > 0 &&
    n <= 256 &&
    f.sizes.get("DATE_TIME") == Some(14) &&
    f.sizes.get("STRING4") == Some(4) &&
    f.sizes.get("STRING8") == Some(8) &&
    f.sizes.get("STRING32") == Some(32) &&
    f.sizes.get("STRING64") == Some(64) else {
    fail("expected one Argo S-profile")
  }
  guard text(data, f.field("DATA_TYPE", 2, ["STRING32"]), 32) ==
    "Argo synthetic profile" &&
    text(data, f.field("FORMAT_VERSION", 2, ["STRING4"]), 4) == "1.0" &&
    text(data, f.field("REFERENCE_DATE_TIME", 2, ["DATE_TIME"]), 14) ==
    "19500101000000" else {
    fail("unsupported S-profile schema or time origin")
  }
  let names = f.field("STATION_PARAMETERS", 2, ["N_PROF", "N_PARAM", "STRING64"])
  let modes = f.field("PARAMETER_DATA_MODE", 2, ["N_PROF", "N_PARAM"])
  let seen : Map[String, Bool] = Map([])
  let mut chla_mode = None
  for i in 0..<n {
    let name = text(data, names + 64 * i, 64)
    if name == "CHLA" {
      guard chla_mode is None else { fail("duplicate CHLA parameter") }
      chla_mode = Some(text(data, modes + i, 1))
    }
    if required.contains(name) {
      guard !seen.contains(name) && data[modes + i] == b'D' else {
        fail("duplicate or non-delayed parameter " + name)
      }
      seen[name] = true
    }
  }
  guard seen.length() == required.length() else {
    fail("missing required S-profile parameter")
  }
  let axis = ["N_PROF"]
  let wmo = text(data, f.field("PLATFORM_NUMBER", 2, ["N_PROF", "STRING8"]), 8)
  let cycle = be32(data, f.field("CYCLE_NUMBER", 4, axis))
  let direction = text(data, f.field("DIRECTION", 2, axis), 1)
  check_identity(wmo, cycle, direction)
  let lat = real64(data, f.field("LATITUDE", 6, axis, units="degree_north"))
  let lon = real64(data, f.field("LONGITUDE", 6, axis, units="degree_east"))
  let juld = real64(
    data,
    f.field("JULD", 6, axis, units="days since 1950-01-01 00:00:00 UTC"),
  )
  let time_qc = quality_code(data[f.field("JULD_QC", 2, axis)])
  guard lat.abs() <= 90 &&
    lon.abs() <= 180 &&
    juld.abs() < 99999 &&
    data[f.field("POSITION_QC", 2, axis)] == b'1' &&
    (time_qc == 1 || time_qc == 8) else {
    fail("invalid S-profile location or time")
  }
  { slots, wmo, cycle, direction, lat, lon, juld, time_qc, chla_mode, }
}

///|
/// Source index, adjusted pressure, adjusted value, error, dPRES, break flag.
/// Use the common pressure coordinate and retain displacement for audit.
pub(all) struct OpticalChannel {
  samples : Array[Array[Double]]
  rejected : Array[Rejected]
  unsampled : Int32
}

///|
fn channel(
  f : File,
  data : Bytes,
  p : Parameter,
  slots : Int32,
  name : String,
  units : String,
) -> OpticalChannel raise {
  let c = f.parameter(name + "_ADJUSTED", units)
  let axes = ["N_PROF", "N_LEVELS"]
  let offset = f.field(name + "_dPRES", 5, axes, units="decibar")
  let raw = f.field(name, 5, axes, units~)
  let raw_qc = f.field(name + "_QC", 2, axes)
  let samples = []
  let rejected = []
  let mut unsampled = 0
  let mut previous = -1.0
  let mut split = false
  for i in 0..<slots {
    let k = i * 4
    let x = real32(data, c.value + k)
    let error = real32(data, c.uncertainty + k)
    let dp = real32(data, offset + k)
    let flag = data[c.qc + i]
    if x == 99999 &&
      flag == b' ' &&
      dp == 99999 &&
      error == 99999 &&
      real32(data, raw + k) == 99999 &&
      data[raw_qc + i] == b' ' {
      unsampled += 1
      continue
    }
    let pressure = real32(data, p.value + k)
    let pe = real32(data, p.uncertainty + k)
    let why = if flag == b'8' {
      "interpolated"
    } else if flag != b'1' {
      "qc"
    } else if !(x >= 0 && x < 99999) {
      "value"
    } else if !(error >= 0 && error < 99999) {
      "uncertainty"
    } else if name == "DOWNWELLING_PAR" && x <= error {
      "below_error"
    } else if !(dp.abs() <= 0.5) {
      "displacement"
    } else if !(data[p.qc + i] == b'1' &&
      pressure >= 0 &&
      pressure <= 10000 &&
      pe >= 0 &&
      pe < 99999) {
      "pressure"
    } else {
      guard pressure > previous else { fail("non-increasing optical pressure") }
      previous = pressure
      samples.push([
        i.to_double(),
        pressure,
        x,
        error,
        dp,
        if split {
          1.0
        } else {
          0.0
        },
      ])
      split = false
      continue
    }
    rejected.push({ index: i, reason: why, })
    if flag != b'8' {
      split = true
    }
  }
  { samples, rejected, unsampled, }
}

///|
pub(all) struct Radiometry {
  wmo : String
  cycle : Int32
  direction : String
  lat : Double
  lon : Double
  juld : Double
  time_qc : Int32
  slots : Int32
  par : OpticalChannel
  chla_mode : String?
  chla : OpticalChannel?
}

///|
pub fn read_radiometry(data : Bytes) -> Radiometry raise {
  let f = parse_file(data)
  let h = synthetic_header(f, data, ["PRES", "DOWNWELLING_PAR"])
  let p = f.parameter("PRES_ADJUSTED", "decibar")
  let par = channel(
    f,
    data,
    p,
    h.slots,
    "DOWNWELLING_PAR",
    "microMoleQuanta/m^2/sec",
  )
  guard !par.samples.is_empty() else { fail("no usable PAR observations") }
  let chla = if h.chla_mode == Some("D") {
    Some(channel(f, data, p, h.slots, "CHLA", "mg/m3"))
  } else {
    None
  }
  {
    wmo: h.wmo,
    cycle: h.cycle,
    direction: h.direction,
    lat: h.lat,
    lon: h.lon,
    juld: h.juld,
    time_qc: h.time_qc,
    slots: h.slots,
    par,
    chla_mode: h.chla_mode,
    chla,
  }
}

///|
fn OpticalChannel::json(self : OpticalChannel) -> Json {
  let rejected : Array[Json] = self.rejected.map(r => {
    "index": Json(r.index),
    "reason": Json(r.reason),
  })
  {
    "samples": Json(self.samples),
    "rejected": Json(rejected),
    "unsampled": Json(self.unsampled),
  }
}

///|
pub fn Radiometry::report(self : Radiometry) -> Json {
  {
    "wmo": Json(self.wmo),
    "cycle": Json(self.cycle),
    "direction": Json(self.direction),
    "lat": Json(self.lat),
    "lon": Json(self.lon),
    "juld": Json(self.juld),
    "time_qc": Json(self.time_qc),
    "slots": Json(self.slots),
    "par": self.par.json(),
    "chla_mode": self.chla_mode.map(x => Json(x)).unwrap_or(Json::null()),
    "chla": match self.chla {
      Some(c) => c.json()
      None => Json::null()
    },
  }
}
