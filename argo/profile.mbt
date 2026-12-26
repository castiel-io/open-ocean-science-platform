///|
/// A delayed-mode observation. Indices are zero-based and never renumbered
/// after quality filtering. Errors are in the units of the adjusted fields.
pub(all) struct Level {
  index : Int32
  p_dbar : Double
  t90_c : Double
  sp : Double
  p_error : Double
  t_error : Double
  sp_error : Double
}

///|
/// A skipped original slot with its first failing check. The reason is
/// "missing", "qc", "range" or "uncertainty", in that order of precedence.
pub(all) struct Rejected {
  index : Int32
  reason : String
}

///|
/// JULD counts days since 1950-01-01 00:00 UTC. A value of 8 in time_qc
/// indicates an estimated time. Only "included" profiles have usable levels.
/// "excluded_mode" and "excluded_location_time" skip all slots. Their raw
/// metadata may contain fill values. "no_eligible_data" has only rejections.
pub(all) struct Profile {
  wmo : String
  cycle : Int32
  index : Int32
  mode : String
  direction : String
  scheme : String
  lat : Double
  lon : Double
  juld : Double
  position_qc : Int32
  time_qc : Int32
  slots : Int32
  status : String
  levels : Array[Level]
  rejected : Array[Rejected]
}

///|
fn text(b : Bytes, start : Int32, len : Int32) -> String raise {
  let value = @utf8.decode(b[start:start + len], ignore_bom=false) catch {
    _ => fail("invalid metadata encoding")
  }
  value.trim(chars=" \u0000").to_owned()
}

///|
fn attr(b : Bytes, c : Column, key : String) -> String raise {
  guard c.attributes.get(key) is Some(a) && a.kind == 2 && a.count <= 512 else {
    fail("missing or invalid attribute " + key)
  }
  text(b, a.offset, a.count)
}

///|
fn File::field(
  self : File,
  name : String,
  kind : Int32,
  axes : Array[String],
  units~ : String = "",
) -> Int32 raise {
  guard self.columns.get(name) is Some(c) && c.kind == kind && c.axes == axes else {
    fail("missing or unsupported field " + name)
  }
  if units != "" && attr(self.bytes, c, "units") != units {
    fail("unexpected units for " + name)
  }
  if name == "TEMP_ADJUSTED" &&
    !attr(self.bytes, c, "long_name").contains("ITS-90") {
    fail("temperature must use ITS-90")
  }
  guard c.attributes.get("_FillValue") is Some(a) &&
    a.kind == kind &&
    a.count == 1 else {
    fail("missing or invalid fill value for " + name)
  }
  let ok = match kind {
    2 => self.bytes[a.offset] == b' '
    4 => be32(self.bytes, a.offset) == 99999
    5 => real32(self.bytes, a.offset) == 99999
    6 =>
      real64(self.bytes, a.offset) ==
      (if name == "JULD" { 999999.0 } else { 99999.0 })
    _ => false
  }
  guard ok && !c.attributes.contains("missing_value") else {
    fail("unsupported fill convention for " + name)
  }
  c.offset
}

///|
priv struct Parameter {
  value : Int32
  qc : Int32
  uncertainty : Int32
}

///|
fn File::parameter(
  self : File,
  name : String,
  units : String,
) -> Parameter raise {
  let axes = ["N_PROF", "N_LEVELS"]
  let value = self.field(name, 5, axes, units~)
  let qc = self.field(name + "_QC", 2, axes)
  let uncertainty = self.field(name + "_ERROR", 5, axes, units~)
  { value, qc, uncertainty, }
}

///|
/// Fields beginning with N_PROF share one record stride when it is
/// unlimited. Fixed arrays advance by their own unpadded row width.
fn File::advance(self : File, i : Int32, width : Int32) -> Int32 {
  i * (if self.profile_stride == 0 { width } else { self.profile_stride })
}

///|
fn Parameter::at_profile(
  self : Parameter,
  f : File,
  i : Int32,
  slots : Int32,
) -> Parameter {
  let offset = f.advance(i, slots * 4)
  {
    value: self.value + offset,
    qc: self.qc + f.advance(i, slots),
    uncertainty: self.uncertainty + offset,
  }
}

///|
fn rejected_reason(
  b : Bytes,
  i : Int32,
  p : Parameter,
  t : Parameter,
  s : Parameter,
  l : Level,
  allow_interpolated_ts~ : Bool = false,
) -> String? {
  if l.p_dbar == 99999 || l.t90_c == 99999 || l.sp == 99999 {
    return Some("missing")
  }
  fn accept_ts(q : Byte) -> Bool {
    q == b'1' || (allow_interpolated_ts && q == b'8')
  }
  if b[p.qc + i] != b'1' || !accept_ts(b[t.qc + i]) || !accept_ts(b[s.qc + i]) {
    return Some("qc")
  }
  guard l.p_dbar >= 0 &&
    l.p_dbar <= 10000 &&
    l.t90_c >= -2.5 &&
    l.t90_c <= 40 &&
    l.sp >= 2 &&
    l.sp <= 41 else {
    return Some("range")
  }
  guard l.p_error >= 0 &&
    l.p_error < 99999 &&
    l.t_error >= 0 &&
    l.t_error < 99999 &&
    l.sp_error >= 0 &&
    l.sp_error < 99999 else {
    return Some("uncertainty")
  }
  None
}

///|
fn quality_code(c : Byte) -> Int32 {
  if c >= b'0' && c <= b'9' {
    c.to_int() - 48
  } else {
    -1
  }
}

///|
fn check_identity(
  wmo : String,
  cycle : Int32,
  direction : String,
) -> Unit raise {
  guard wmo.length() >= 5 &&
    cycle >= 0 &&
    cycle < 99999 &&
    (direction == "A" || direction == "D") else {
    fail("invalid Argo identity or direction")
  }
  let mut nonzero = false
  for c in wmo {
    guard c >= '0' && c <= '9' else { fail("invalid WMO number") }
    if c != '0' {
      nonzero = true
    }
  }
  guard nonzero else { fail("invalid WMO number") }
}

///|
/// Read Argo 3.1 core profiles in CDF-1 or CDF-2. The profile axis may
/// be fixed or the leading unlimited dimension; level counts stay fixed.
/// A malformed layout or non-increasing accepted pressure fails the file.
/// Profile exclusions and individual rejected slots remain inspectable.
/// The file limit is 16 MiB, up to 16 profiles with at most 10,000 slots each.
/// This reader accepts adjusted values with all three flags equal to 1,
/// nonnegative errors, pressure 0–10000 dbar, temperature −2.5–40 °C and
/// practical salinity 2–41. Positions must have QC 1. Time QC can be 1 or 8.
pub fn read(data : Bytes) -> Array[Profile] raise {
  let f = parse_file(data)
  guard f.sizes.get("N_PROF") is Some(count) &&
    count > 0 &&
    count <= 16 &&
    f.sizes.get("N_LEVELS") is Some(slots) &&
    slots > 0 &&
    slots <= 10000 &&
    f.sizes.get("DATE_TIME") == Some(14) &&
    f.sizes.get("STRING4") == Some(4) &&
    f.sizes.get("STRING8") == Some(8) &&
    f.sizes.get("STRING16") == Some(16) &&
    f.sizes.get("STRING256") == Some(256) else {
    fail("unsupported Argo dimensions")
  }
  let kind = f.field("DATA_TYPE", 2, ["STRING16"])
  let version = f.field("FORMAT_VERSION", 2, ["STRING4"])
  let epoch = f.field("REFERENCE_DATE_TIME", 2, ["DATE_TIME"])
  guard text(data, kind, 16) == "Argo profile" &&
    text(data, version, 4) == "3.1" &&
    text(data, epoch, 14) == "19500101000000" else {
    fail("unsupported Argo schema or time origin")
  }
  let platform = f.field("PLATFORM_NUMBER", 2, ["N_PROF", "STRING8"])
  let sampling = f.field("VERTICAL_SAMPLING_SCHEME", 2, ["N_PROF", "STRING256"])
  let axis = ["N_PROF"]
  let cycles = f.field("CYCLE_NUMBER", 4, axis)
  let modes = f.field("DATA_MODE", 2, axis)
  let directions = f.field("DIRECTION", 2, axis)
  let lats = f.field("LATITUDE", 6, axis, units="degree_north")
  let lons = f.field("LONGITUDE", 6, axis, units="degree_east")
  let dates = f.field(
    "JULD",
    6,
    axis,
    units="days since 1950-01-01 00:00:00 UTC",
  )
  let times = f.field("JULD_QC", 2, axis)
  let positions = f.field("POSITION_QC", 2, axis)
  let pressure = f.parameter("PRES_ADJUSTED", "decibar")
  let temperature = f.parameter("TEMP_ADJUSTED", "degree_Celsius")
  let salinity = f.parameter("PSAL_ADJUSTED", "psu")
  let result : Array[Profile] = []
  for i in 0..<count {
    let wmo = text(data, platform + f.advance(i, 8), 8)
    let cycle = be32(data, cycles + f.advance(i, 4))
    let flag = f.advance(i, 1)
    let mode = text(data, modes + flag, 1)
    let direction = text(data, directions + flag, 1)
    check_identity(wmo, cycle, direction)
    guard mode == "D" || mode == "A" || mode == "R" else {
      fail("invalid Argo mode")
    }
    let description = text(data, sampling + f.advance(i, 256), 256)
    guard !description.is_empty() else { fail("missing sampling scheme") }
    let scheme = description.split(":").to_array()[0].trim().to_owned()
    guard !scheme.is_empty() else { fail("missing sampling scheme") }
    for c in scheme {
      guard c >= ' ' && c <= '~' else { fail("invalid sampling scheme") }
    }
    let coord = f.advance(i, 8)
    let lat = real64(data, lats + coord)
    let lon = real64(data, lons + coord)
    let juld = real64(data, dates + coord)
    let time_qc = quality_code(data[times + flag])
    let position_qc = quality_code(data[positions + flag])
    let levels : Array[Level] = []
    let rejected : Array[Rejected] = []
    let status = if mode != "D" {
      "excluded_mode"
    } else if !(lat.abs() <= 90 &&
      lon.abs() <= 180 &&
      juld.abs() < 99999 &&
      position_qc == 1 &&
      (time_qc == 1 || time_qc == 8)) {
      "excluded_location_time"
    } else {
      let p = pressure.at_profile(f, i, slots)
      let t = temperature.at_profile(f, i, slots)
      let s = salinity.at_profile(f, i, slots)
      let mut prev = -1.0
      for j in 0..<slots {
        let l : Level = {
          index: j,
          p_dbar: real32(data, p.value + j * 4),
          t90_c: real32(data, t.value + j * 4),
          sp: real32(data, s.value + j * 4),
          p_error: real32(data, p.uncertainty + j * 4),
          t_error: real32(data, t.uncertainty + j * 4),
          sp_error: real32(data, s.uncertainty + j * 4),
        }
        if rejected_reason(data, j, p, t, s, l) is Some(reason) {
          rejected.push({ index: j, reason, })
          continue
        }
        guard l.p_dbar > prev else { fail("non-increasing pressure") }
        prev = l.p_dbar
        levels.push(l)
      }
      if levels.is_empty() {
        "no_eligible_data"
      } else {
        "included"
      }
    }
    result.push({
      wmo,
      cycle,
      index: i,
      mode,
      direction,
      scheme,
      lat,
      lon,
      juld,
      time_qc,
      position_qc,
      slots,
      status,
      levels,
      rejected,
    })
  }
  result
}
