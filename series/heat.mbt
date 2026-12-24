///|
/// NOAA basin annual tables report 10^22 J. Keep values and standard
/// errors in ZJ. The depth bounds come from the chosen file, not its header.
priv struct HeatYear {
  year : Int32
  world : Double
  north : Double
  south : Double
  world_se : Double
  north_se : Double
  south_se : Double
}

///|
fn annual_table(text : String) -> Array[HeatYear] raise {
  let rows : Array[HeatYear] = []
  let mut header = false
  for raw in text.trim().split("\n") {
    guard raw.length() <= 512 else { fail("Annual row too long.") }
    let parts = words(raw.trim().replace_all(old="\t", new=" ")[:])
    if !header {
      guard parts == words("YEAR WO WOse NH NHse SH SHse") else {
        fail("Expected annual basin heat table.")
      }
      header = true
      continue
    }
    guard parts.length() == 7 &&
      parts[0].length() == 8 &&
      parts[0][4:] == ".500" else {
      fail("Expected a midyear and six measurements.")
    }
    let year = digits(parts[0][:4])
    guard year >= 1800 &&
      year <= 3000 &&
      (rows.is_empty() || rows[rows.length() - 1].year + 1 == year) else {
      fail("Expected consecutive heat years.")
    }
    let a = []
    for i in 1..<=6 {
      let x = decimal(parts[i])
      guard x.abs() < 999 && (i % 2 == 1 || x >= 0) else {
        fail("Invalid heat value or standard error.")
      }
      a.push(x * 10)
    }
    // One unit in the last printed decimal place, after conversion to ZJ.
    guard (a[0] - a[2] - a[4]).abs() <= 0.010000001 else {
      fail("Hemisphere totals do not agree with the world total.")
    }
    rows.push({
      year,
      world: a[0],
      world_se: a[1],
      north: a[2],
      north_se: a[3],
      south: a[4],
      south_se: a[5],
    })
  }
  guard rows.length() >= 2 else { fail("Need at least two years.") }
  rows
}

///|
fn trend(
  rows : Array[HeatYear],
  first : Int32,
  last : Int32,
  value : (HeatYear) -> Double,
) -> Json {
  let start = first - rows[0].year
  let stop = last - rows[0].year
  let middle = (start + stop).to_double() / 2
  let mut xy = 0.0
  let mut xx = 0.0
  for i in start..<=stop {
    let x = i.to_double() - middle
    xy += x * value(rows[i])
    xx += x * x
  }
  {
    "change_zj": Json(value(rows[stop]) - value(rows[start])),
    "slope_zj_year": Json(xy / xx),
  }
}

///|
fn heat_window(rows : Array[HeatYear], first : Int32, last : Int32) -> Json {
  {
    "start": Json(first),
    "end": Json(last),
    "years": Json(last - first + 1),
    "world": trend(rows, first, last, x => x.world),
    "north": trend(rows, first, last, x => x.north),
    "south": trend(rows, first, last, x => x.south),
  }
}

///|
/// Compare equal time windows without adding overlapping depth ranges.
fn heat_records(
  upper : String,
  full : String,
  detail : Bool,
) -> Array[Json] raise {
  let shallow = annual_table(upper)
  let deep = annual_table(full)
  let first = shallow[0].year.max(deep[0].year)
  let last = shallow[shallow.length() - 1].year.min(
    deep[deep.length() - 1].year,
  )
  guard first < last else { fail("Need at least two shared years.") }
  let result = [Json::null()]
  let layers : Array[Json] = []
  for (depth, rows) in [(700, shallow), (2000, deep)] {
    layers.push({
      "bottom_m": Json(depth),
      "all": heat_window(rows, rows[0].year, rows[rows.length() - 1].year),
      "common": heat_window(rows, first, last),
    })
    if detail {
      for r in rows {
        result.push({
          "kind": "heat_year",
          "bottom_m": Json(depth),
          "year": Json(r.year),
          "world_zj": Json(r.world),
          "north_zj": Json(r.north),
          "south_zj": Json(r.south),
          "world_se_zj": Json(r.world_se),
          "north_se_zj": Json(r.north_se),
          "south_se_zj": Json(r.south_se),
        })
      }
    }
  }
  result[0] = { "kind": "heat", "layers": Json::array(layers) }
  result
}
