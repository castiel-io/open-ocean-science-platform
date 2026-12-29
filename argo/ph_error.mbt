///|
/// Metadata diagnostic, independent of whether measured pH passes QC.
/// All indices refer to the original file. No correction is inferred.
#derive(ToJson)
pub(all) struct PhErrorReport {
  wmo : String
  cycle : Int32
  direction : String
  profile : Int32
  oxygen_mode : String
  status : String
  ph_error_count : Int32
  ph_qc1 : Int32
  oxygen_pairs : Int32
  missing_oxygen : Int32
  formula_matches : Int32
  max_abs_residual : Double?
  nitrate_pairs : Int32
  nitrate_identical : Int32
}

///|
fn error_value(data : Bytes, offset : Int32) -> Double? raise {
  let x = real32(data, offset)
  if x == 99999 {
    return None
  }
  guard x >= 0 && x < 99999 else { fail("invalid adjusted error") }
  Some(x)
}

///|
/// Screen a single-cycle B-Argo 3.1 file for the numeric nitrate error
/// expression in the pH uncertainty field. See docs/argo-ph.md.
/// Require co-sampled oxygen. Nitrate provides optional corroboration.
pub fn check_ph_error(data : Bytes) -> PhErrorReport raise {
  let f = parse_file(data)
  guard f.sizes.get("N_PROF") is Some(groups) &&
    groups > 0 &&
    groups <= 64 &&
    f.sizes.get("N_LEVELS") is Some(levels) &&
    levels > 0 &&
    levels <= 10000 &&
    f.sizes.get("N_PARAM") is Some(n) &&
    n > 0 &&
    n <= 256 &&
    f.sizes.get("STRING4") == Some(4) &&
    f.sizes.get("STRING8") == Some(8) &&
    f.sizes.get("STRING32") == Some(32) &&
    f.sizes.get("STRING64") == Some(64) &&
    text(data, f.field("DATA_TYPE", 2, ["STRING32"]), 32) == "B-Argo profile" &&
    text(data, f.field("FORMAT_VERSION", 2, ["STRING4"]), 4) == "3.1" else {
    fail("expected B-Argo profile 3.1")
  }
  let names = f.field("STATION_PARAMETERS", 2, ["N_PROF", "N_PARAM", "STRING64"])
  let modes = f.field("PARAMETER_DATA_MODE", 2, ["N_PROF", "N_PARAM"])
  let id = f.field("PLATFORM_NUMBER", 2, ["N_PROF", "STRING8"])
  let cy = f.field("CYCLE_NUMBER", 4, ["N_PROF"])
  let dir = f.field("DIRECTION", 2, ["N_PROF"])
  let wmo = text(data, id, 8)
  let cycle = be32(data, cy)
  let direction = text(data, dir, 1)
  check_identity(wmo, cycle, direction)
  let mut ph = None
  let mut nitrate = None
  for i in 0..<groups {
    guard text(data, id + f.advance(i, 8), 8) == wmo &&
      be32(data, cy + f.advance(i, 4)) == cycle &&
      text(data, dir + f.advance(i, 1), 1) == direction else {
      fail("expected one float, cycle and direction")
    }
    let params : Map[String, String] = Map([])
    for j in 0..<n {
      let key = text(data, names + f.advance(i, n * 64) + j * 64, 64)
      if key == "" {
        continue
      }
      guard !params.contains(key) else { fail("duplicate parameter") }
      params[key] = text(data, modes + f.advance(i, n) + j, 1)
    }
    if params.contains("PH_IN_SITU_TOTAL") {
      guard ph is None &&
        params.get("PH_IN_SITU_TOTAL") == Some("D") &&
        params.get("DOXY") is Some(mode) &&
        (mode == "A" || mode == "D") else {
        fail("expected one delayed pH group with adjusted oxygen")
      }
      ph = Some((i, mode))
    }
    if params.get("NITRATE") is Some("A" | "D") {
      guard nitrate is None else { fail("ambiguous nitrate group") }
      nitrate = Some(i)
    }
  }
  guard ph is Some((profile, oxygen_mode)) else { fail("missing pH group") }
  let axes = ["N_PROF", "N_LEVELS"]
  let stride = levels * 4
  let pres = f.field("PRES", 5, axes, units="decibar")
  let base = f.advance(profile, stride)
  let pe = f.field(
      "PH_IN_SITU_TOTAL_ADJUSTED_ERROR",
      5,
      axes,
      units="dimensionless",
    ) +
    base
  let qc = f.field("PH_IN_SITU_TOTAL_ADJUSTED_QC", 2, axes) +
    f.advance(profile, levels)
  let oe = f.field("DOXY_ADJUSTED_ERROR", 5, axes, units="micromole/kg") + base
  // Match exact raw pressure across sampling schemes. Reject ambiguous keys.
  let no3 : Map[Int32, Double] = Map([])
  fn pressure_key(offset : Int32) -> Int32 raise {
    let p = real32(data, pres + offset)
    guard p >= -10 && p <= 12000 else { fail("invalid sampling pressure") }
    if p == 0 {
      0
    } else {
      be32(data, pres + offset)
    }
  }
  if nitrate is Some(group) {
    let ne = f.field("NITRATE_ADJUSTED_ERROR", 5, axes, units="micromole/kg")
    for j in 0..<levels {
      let k = f.advance(group, stride) + j * 4
      if error_value(data, ne + k) is Some(value) {
        let key = pressure_key(k)
        guard !no3.contains(key) else { fail("duplicate nitrate pressure") }
        no3[key] = value
      }
    }
  }
  let seen : Map[Int32, Bool] = Map([])
  let mut ph_qc1 = 0
  let mut oxygen_pairs = 0
  let mut formula_matches = 0
  let mut nitrate_pairs = 0
  let mut nitrate_identical = 0
  let mut worst = 0.0
  let mut low = 99999.0
  let mut high = 0.0
  for j in 0..<levels {
    guard error_value(data, pe + j * 4) is Some(value) else { continue }
    let key = pressure_key(base + j * 4)
    guard !seen.contains(key) else { fail("duplicate pH pressure") }
    seen[key] = true
    if data[qc + j] == b'1' {
      ph_qc1 += 1
    }
    if no3.get(key) is Some(x) {
      nitrate_pairs += 1
      if value == x {
        nitrate_identical += 1
      }
    }
    guard error_value(data, oe + j * 4) is Some(o) else { continue }
    oxygen_pairs += 1
    let residual = (value - (1.0 + o / 10.0)).abs()
    if residual > worst {
      worst = residual
    }
    if residual < 0.000001 {
      formula_matches += 1
      if o < low {
        low = o
      }
      if o > high {
        high = o
      }
    }
  }
  let status = ph_error_status(oxygen_pairs, formula_matches, high - low)
  {
    wmo,
    cycle,
    direction,
    profile,
    oxygen_mode,
    status,
    ph_error_count: seen.length(),
    ph_qc1,
    oxygen_pairs,
    missing_oxygen: seen.length() - oxygen_pairs,
    formula_matches,
    max_abs_residual: if oxygen_pairs > 0 {
      Some(worst)
    } else {
      None
    },
    nitrate_pairs,
    nitrate_identical,
  }
}

///|
// Screening thresholds are heuristics, independent of the Argo QC flags.
fn ph_error_status(
  oxygen_pairs : Int32,
  formula_matches : Int32,
  span : Double,
) -> String {
  if oxygen_pairs < 5 {
    "insufficient"
  } else if formula_matches < 5 {
    "no_pattern"
  } else if span < 0.001 {
    "insufficient"
  } else if formula_matches == oxygen_pairs {
    "suspect_nitrate_formula"
  } else {
    "partial_match"
  }
}
