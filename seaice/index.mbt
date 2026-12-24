///|
/// One calendar month of a hemisphere, in millions of square kilometres.
pub(all) struct Month {
  year : Int32
  month : Int32
  region : String
  extent : Double?
  area : Double?
}

///|
fn digits(s : StringView) -> Bool {
  if s.length() == 0 || s.length() > 8 {
    return false
  }
  for i in 0..<s.length() {
    if s[i] < '0' || s[i] > '9' {
      return false
    }
  }
  true
}

///|
fn reading(s : StringView) -> Double? raise {
  if s == "-9999" || s.is_empty() {
    return None
  }
  let ok = match s.split_once(".") {
    Some((a, b)) => digits(a) && digits(b)
    None => digits(s)
  }
  guard ok else { fail("Invalid monthly sea ice value.") }
  Some(@string.parse_double(s))
}

///|
fn dataset(s : StringView) -> Bool {
  s.length() == 10 && s.has_prefix("NSIDC-") && digits(s[6:])
}

///|
fn group(rows : Array[Month]) -> Int32 raise {
  guard !rows.is_empty() && rows.length() <= 1023 else {
    fail("Missing or overlong series.")
  }
  let head = rows[0]
  guard (head.region == "N" || head.region == "S") &&
    head.month >= 1 &&
    head.month <= 12 else {
    fail("Invalid region or month.")
  }
  let mut previous = 1977
  for r in rows {
    guard r.region == head.region &&
      r.month == head.month &&
      r.year > previous &&
      r.year <= 3000 else {
      fail("Use ascending years for a single hemisphere and month.")
    }
    for v in [r.extent, r.area] {
      if v is Some(x) {
        guard x >= 0 && x <= 30 else {
          fail("Expected millions of square kilometres.")
        }
      }
    }
    if r.extent is Some(x) && r.area is Some(a) && a > x {
      fail("Sea ice area exceeds extent.")
    }
    previous = r.year
  }
  (if head.region == "N" { 0 } else { 12 }) + head.month - 1
}

///|
/// NSIDC Sea Ice Index v4 monthly CSV. A quoted pair of source datasets
/// is valid. Missing area need not mean missing extent.
pub fn parse(text : String) -> Array[Month] raise {
  guard text.length() <= 262144 else { fail("Sea ice file too large.") }
  let out : Array[Month] = []
  let mut header = false
  for raw in text.trim().split("\n") {
    guard raw.length() <= 256 else { fail("Overlong monthly row.") }
    let fields = raw.split(",").map(s => s.trim()).to_array()
    if !header {
      guard fields
        is ["year", "mo", "source_dataset", "region", "extent", "area"] else {
        fail("Expected monthly Sea Ice Index CSV.")
      }
      header = true
      continue
    }
    guard (fields.length() == 6 || fields.length() == 7) &&
      out.length() < 1023 &&
      fields[0].length() == 4 &&
      digits(fields[0]) &&
      fields[1].length() <= 2 &&
      digits(fields[1]) else {
      fail("Invalid monthly row.")
    }
    let k = fields.length() - 3
    let extent = reading(fields[k + 1])
    let area = reading(fields[k + 2])
    if k == 3 {
      guard dataset(fields[2]) ||
        (fields[2] == "-9999" && extent is None && area is None) else {
        fail("Invalid source dataset.")
      }
    } else {
      guard fields[2].strip_prefix("\"") is Some(a) &&
        fields[3].strip_suffix("\"") is Some(b) &&
        dataset(a) &&
        dataset(b) else {
        fail("Expected two quoted source identifiers.")
      }
    }
    out.push({
      year: @string.parse_int(fields[0]),
      month: @string.parse_int(fields[1]),
      region: fields[k].to_owned(),
      extent,
      area,
    })
  }
  ignore(group(out))
  out
}

///|
fn num(value : Double?) -> Json {
  match value {
    Some(x) => Json(x)
    None => Json::null()
  }
}

///|
fn deviation(value : Double?, base : Double?, percent : Bool) -> Json {
  guard value is Some(x) && base is Some(b) else { return Json::null() }
  if !percent {
    return Json(x - b)
  }
  if b > 0 {
    Json(100.0 * (x - b) / b)
  } else {
    Json::null()
  }
}

///|
/// Separate support and reference checks for each of area and extent.
/// Records need not include every year. Preserve the actual year offsets.
fn metric(
  rows : Array[Month],
  first : Int32,
  last : Int32,
  get : (Month) -> Double?,
) -> (Json, Double?) {
  let mut n = 0
  let mut ref_n = 0
  let mut total = 0.0
  let mut min = 0.0
  let mut low = Json::null()
  let mut high = Json::null()
  let mut max = 0.0
  let mut xbar = 0.0
  let mut ybar = 0.0
  let mut xx = 0.0
  let mut xy = 0.0
  for r in rows {
    guard get(r) is Some(y) else { continue }
    if r.year >= first && r.year <= last {
      ref_n += 1
      total += y
    }
    if n == 0 || y < min {
      min = y
      low = Json(r.year)
    }
    if n == 0 || y > max {
      max = y
      high = Json(r.year)
    }
    n += 1
    let x = (r.year - rows[0].year).to_double()
    let dx = x - xbar
    xbar += dx / n.to_double()
    ybar += (y - ybar) / n.to_double()
    xx += dx * (x - xbar)
    xy += dx * (y - ybar)
  }
  let base = if ref_n * 5 >= 4 * (last - first + 1) {
    Some(total / ref_n.to_double())
  } else {
    None
  }
  let slope = if n >= 3 { Some(10.0 * xy / xx) } else { None }
  let span = rows[rows.length() - 1].year - rows[0].year + 1
  (
    {
      "valid_years": Json(n),
      "missing_years": Json(span - n),
      "baseline_years": Json(ref_n),
      "baseline_mkm2": num(base),
      "minimum_year": low,
      "maximum_year": high,
      "minimum_mkm2": if n > 0 {
        Json(min)
      } else {
        Json::null()
      },
      "maximum_mkm2": if n > 0 {
        Json(max)
      } else {
        Json::null()
      },
      "trend_mkm2_per_decade": num(slope),
      "trend_pct_per_decade": if slope is Some(s) && base is Some(b) && b > 0 {
        Json(100.0 * s / b)
      } else {
        Json::null()
      },
    },
    base,
  )
}

///|
/// Summarize 1..24 distinct region/month series in N then S calendar order.
/// Baseline mean requires 80% coverage. Percentages use this fixed mean.
pub fn analyze(
  tables : Array[Array[Month]],
  first~ : Int32 = 1981,
  last~ : Int32 = 2010,
  detail~ : Bool = false,
) -> Array[Json] raise {
  guard tables.length() >= 1 &&
    tables.length() <= 24 &&
    first >= 1978 &&
    last <= 3000 &&
    first <= last else {
    fail("Invalid table count or reference years.")
  }
  let sorted : Array[Array[Month]?] = Array::make(24, None)
  for rows in tables {
    let i = group(rows)
    guard sorted[i] is None else { fail("Duplicate region and month.") }
    sorted[i] = Some(rows)
  }
  let periods : Array[Json] = []
  let out = [Json::null()]
  for table in sorted {
    guard table is Some(rows) else { continue }
    let a = rows[0]
    let end = rows[rows.length() - 1].year
    let (extent, eb) = metric(rows, first, last, r => r.extent)
    let (area, ab) = metric(rows, first, last, r => r.area)
    periods.push({
      "region": Json(a.region),
      "month": Json(a.month),
      "start_year": Json(a.year),
      "end_year": Json(end),
      "extent": extent,
      "area": area,
    })
    if detail {
      let mut k = 0
      for year in a.year..<=end {
        let present = rows[k].year == year
        let e = if present { rows[k].extent } else { None }
        let v = if present { rows[k].area } else { None }
        out.push({
          "kind": "sea_ice_month",
          "region": Json(a.region),
          "month": Json(a.month),
          "year": Json(year),
          "reported": Json(present),
          "extent_mkm2": num(e),
          "area_mkm2": num(v),
          "extent_anomaly_mkm2": deviation(e, eb, false),
          "area_anomaly_mkm2": deviation(v, ab, false),
          "extent_anomaly_pct": deviation(e, eb, true),
          "area_anomaly_pct": deviation(v, ab, true),
        })
        if present {
          k += 1
        }
      }
    }
  }
  out[0] = {
    "kind": "sea_ice",
    "baseline_start": Json(first),
    "baseline_end": Json(last),
    "periods": Json::array(periods),
  }
  out
}
