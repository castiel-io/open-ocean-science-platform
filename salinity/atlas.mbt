///|
/// A read-only 4 degree SAAR grid. All data, including geographic boundaries,
/// come from the caller. No table is built into the program.
pub struct Atlas {
  priv pressure : Array[Double]
  priv levels : Array[Int32]
  priv ratios : Array[Double]
  priv divide : Line
  priv west : Line
  priv east : Line
}

///|
priv struct Line {
  axis : Array[Double]
  values : Array[Double]
}

///|
/// Read a numeric initializer only. Never compile or execute input text.
fn vector(text : String, name : String, count : Int32) -> Array[Double] raise {
  guard text.split_once("\{name}[\{count}]") is Some((_, tail)) &&
    tail.split_once("{") is Some((sign, source)) &&
    sign.trim() == "=" &&
    source.split_once("}") is Some((numbers, _)) else {
    fail("missing vector \{name}")
  }
  let values : Array[Double] = []
  for item in numbers.split(",") {
    guard values.length() < count else { fail("oversized vector \{name}") }
    let x = @string.parse_double(item.trim())
    guard !x.is_nan() && !x.is_inf() else { fail("non-finite \{name}") }
    values.push(x)
  }
  guard values.length() == count else { fail("short vector \{name}") }
  values
}

///|
fn check_axis(xs : Array[Double], low : Double, high : Double) -> Unit raise {
  for i, x in xs {
    guard x >= low && x <= high && (i == 0 || x > xs[i - 1]) else {
      fail("invalid axis")
    }
  }
}

///|
fn line(
  source : String,
  x : String,
  y : String,
  count : Int32,
  by_latitude : Bool,
) -> Line raise {
  let axis = vector(source, x, count)
  let values = vector(source, y, count)
  let bound = if by_latitude { 90.0 } else { 360.0 }
  check_axis(axis, if by_latitude { -90.0 } else { 0.0 }, bound)
  for v in values {
    guard (if by_latitude { v >= 0 && v <= 360 } else { v.abs() <= 90 }) else {
      fail("invalid boundary")
    }
  }
  { axis, values, }
}

///|
/// Parse numeric data from the unmodified GSW-C 3.06.16 gsw_saar_data.h
/// and gsw_internal_const.h supplied as text, in that order.
/// The caller is responsible for the source and integrity of both files.
pub fn Atlas::read(grid : String, boundaries : String) -> Atlas raise {
  guard grid.length() <= 16000000 &&
    boundaries.length() <= 1000000 &&
    grid.contains("3.06.16") else {
    fail("expected a 3.06.16 atlas")
  }
  for i, x in vector(grid, "longs_ref", 91) {
    guard x == (4 * i).to_double() else { fail("longitude grid") }
  }
  for j, y in vector(grid, "lats_ref", 45) {
    guard y == (4 * j - 86).to_double() else { fail("latitude grid") }
  }
  let pressure = vector(grid, "p_ref", 45)
  check_axis(pressure, 0, 12000)
  guard pressure[0] == 0 else { fail("surface missing") }
  let levels : Array[Int32] = []
  for n in vector(grid, "ndepth_ref", 4095) {
    if n == 9.0e90 {
      levels.push(0)
    } else {
      guard n >= 0 && n <= 45 && n.floor() == n else {
        fail("invalid wet depth count")
      }
      levels.push(n.to_int())
    }
  }
  let ratios = vector(grid, "saar_ref", 184275)
  for v in ratios {
    guard v == 9.0e90 || v.abs() < 1.0 else { fail("invalid anomaly ratio") }
  }
  let divide = line(boundaries, "longs_pan", "lats_pan", 6, false)
  let west = line(boundaries, "yb_left", "xb_left", 3, true)
  let east = line(boundaries, "yb_right", "xb_right", 2, true)
  { pressure, levels, ratios, divide, west, east, }
}
