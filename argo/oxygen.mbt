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
  for i in 0..<n {
    let name = text(data, names + 64 * i, 64)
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
    unsampled,
    levels,
    rejected,
  }
}
