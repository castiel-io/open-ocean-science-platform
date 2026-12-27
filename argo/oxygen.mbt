///|
/// Adjusted oxygen and co-located CTD values on an Argo S-profile axis.
/// Temperatures and salinities with QC 8 were interpolated by the provider.
pub(all) struct OxygenLevel {
  water : Level
  temp_qc : Int32
  psal_qc : Int32
  doxy_umol_kg : Double
  doxy_error_umol_kg : Double
}

///|
pub(all) struct OxygenProfile {
  wmo : String
  cycle : Int32
  direction : String
  lat : Double
  lon : Double
  juld : Double
  time_qc : Int32
  slots : Int32
  unsampled : Int32
  chlorophyll : Chlorophyll?
  levels : Array[OxygenLevel]
  rejected : Array[Rejected]
}

///|
/// Read a single delayed-mode synthetic profile (format 1.0). Resolve
/// parameter modes by name, independently of parameter order and filename.
pub fn read_oxygen(data : Bytes) -> OxygenProfile raise {
  let f = parse_file(data)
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
    if name == "PRES" || name == "TEMP" || name == "PSAL" || name == "DOXY" {
      guard !seen.contains(name) && data[modes + i] == b'D' else {
        fail("duplicate or non-delayed parameter " + name)
      }
      seen[name] = true
    }
  }
  guard seen.length() == 4 else { fail("missing CTD or DOXY parameter") }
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
  let p = f.parameter("PRES_ADJUSTED", "decibar")
  let t = f.parameter("TEMP_ADJUSTED", "degree_Celsius")
  let s = f.parameter("PSAL_ADJUSTED", "psu")
  let o = f.parameter("DOXY_ADJUSTED", "micromole/kg")
  let axes = ["N_PROF", "N_LEVELS"]
  let raw = f.field("DOXY", 5, axes, units="micromole/kg")
  let raw_qc = f.field("DOXY_QC", 2, axes)
  let offset = f.field("DOXY_dPRES", 5, axes, units="decibar")
  let levels = []
  let rejected : Array[Rejected] = []
  let mut unsampled = 0
  let mut prev = -1.0
  for i in 0..<slots {
    let k = i * 4
    let value = real32(data, o.value + k)
    let error = real32(data, o.uncertainty + k)
    let dp = real32(data, offset + k)
    // CTD-only slots between oxygen samples are common on the merged grid.
    // Any evidence of an attempted oxygen observation keeps the slot in QC.
    if value == 99999 &&
      data[o.qc + i] == b' ' &&
      real32(data, raw + k) == 99999 &&
      data[raw_qc + i] == b' ' &&
      error == 99999 &&
      dp == 99999 {
      unsampled += 1
      continue
    }
    let water : Level = {
      index: i,
      p_dbar: real32(data, p.value + k),
      t90_c: real32(data, t.value + k),
      sp: real32(data, s.value + k),
      p_error: real32(data, p.uncertainty + k),
      t_error: real32(data, t.uncertainty + k),
      sp_error: real32(data, s.uncertainty + k),
    }
    let reason = if value == 99999 {
      Some("doxy_missing")
    } else if data[o.qc + i] != b'1' {
      Some("doxy_qc")
    } else if dp != 0 {
      Some("doxy_pressure")
    } else if !(value >= 0 && value <= 600) {
      Some("doxy_range")
    } else if !(error >= 0 && error < 99999) {
      Some("doxy_uncertainty")
    } else {
      rejected_reason(data, i, p, t, s, water, allow_interpolated_ts=true)
    }
    if reason is Some(why) {
      rejected.push({ index: i, reason: why, })
      continue
    }
    guard water.p_dbar > prev else { fail("non-increasing oxygen pressure") }
    prev = water.p_dbar
    levels.push({
      water,
      temp_qc: quality_code(data[t.qc + i]),
      psal_qc: quality_code(data[s.qc + i]),
      doxy_umol_kg: value,
      doxy_error_umol_kg: error,
    })
  }
  {
    wmo,
    cycle,
    direction,
    lat,
    lon,
    juld,
    time_qc,
    slots,
    chlorophyll: match chla_mode {
      Some(mode) => Some(read_pigment(f, data, mode, slots, levels))
      None => None
    },
    unsampled,
    levels,
    rejected,
  }
}

///|
pub(all) struct PigmentLevel {
  index : Int32
  mg_m3 : Double
  error_mg_m3 : Double
}

///|
/// Only exact, QC-screened pairs are eligible for the joint profile.
pub(all) struct Chlorophyll {
  mode : String
  unsampled : Int32?
  paired : Array[PigmentLevel]
  rejected : Array[Rejected]
}

///|
fn read_pigment(
  f : File,
  data : Bytes,
  mode : String,
  slots : Int32,
  oxygen : Array[OxygenLevel],
) -> Chlorophyll raise {
  let paired = []
  let rejected = []
  guard mode == "D" else { return { mode, unsampled: None, paired, rejected, } }
  let axes = ["N_PROF", "N_LEVELS"]
  let c = f.parameter("CHLA_ADJUSTED", "mg/m3")
  let raw = f.field("CHLA", 5, axes, units="mg/m3")
  let qc = f.field("CHLA_QC", 2, axes)
  let offset = f.field("CHLA_dPRES", 5, axes, units="decibar")
  let mut unsampled = 0
  let mut j = 0
  for i in 0..<slots {
    let k = 4 * i
    let x = real32(data, c.value + k)
    let e = real32(data, c.uncertainty + k)
    let dp = real32(data, offset + k)
    if x == 99999 &&
      e == 99999 &&
      dp == 99999 &&
      data[c.qc + i] == b' ' &&
      real32(data, raw + k) == 99999 &&
      data[qc + i] == b' ' {
      unsampled += 1
      continue
    }
    while j < oxygen.length() && oxygen[j].water.index < i {
      j += 1
    }
    let reason = if x == 99999 {
      "chla_missing"
    } else if data[c.qc + i] != b'1' {
      "chla_qc"
    } else if dp != 0 {
      "chla_pressure"
    } else if !(x >= 0 && x < 99999) {
      "chla_range"
    } else if !(e >= 0 && e < 99999) {
      "chla_uncertainty"
    } else if j == oxygen.length() || oxygen[j].water.index != i {
      "unpaired_oxygen"
    } else {
      paired.push({ index: i, mg_m3: x, error_mg_m3: e, })
      continue
    }
    rejected.push({ index: i, reason, })
  }
  { mode, unsampled: Some(unsampled), paired, rejected, }
}

///|
/// Compact transport for the workbench, preserving the source level number.
pub fn Chlorophyll::rows(self : Chlorophyll) -> Array[Array[Double]] {
  self.paired.map(p => [p.index.to_double(), p.mg_m3, p.error_mg_m3])
}

///|
pub fn Chlorophyll::report(self : Chlorophyll, levels~ : Bool = true) -> Json {
  let rejected : Array[Json] = self.rejected.map(r => {
    "index": Json(r.index),
    "reason": Json(r.reason),
  })
  {
    "mode": Json(self.mode),
    "unsampled": match self.unsampled {
      Some(n) => Json(n)
      None => Json::null()
    },
    "accepted": Json(self.paired.length()),
    "rejected": Json(rejected),
    "samples": if levels {
      Json(self.rows())
    } else {
      Json::array([])
    },
  }
}
