///|
/// A signature identifies a possible container, not a validated dataset.
/// HDF5 stores the signature at offset 0 or 512 * 2^n after a user block.
/// https://support.hdfgroup.org/documentation/hdf5/latest/_f_m_t3.html
pub(all) enum Container {
  Cdf1
  Cdf2
  Cdf5
  Hdf5(Int32)
  Unknown
}

///|
pub fn detect_container(data : Bytes) -> Container {
  if data.has_prefix(b"CDF\x01") {
    return Cdf1
  }
  if data.has_prefix(b"CDF\x02") {
    return Cdf2
  }
  if data.has_prefix(b"CDF\x05") {
    return Cdf5
  }
  let mut offset = 0
  while offset <= data.length() - 8 {
    if data[offset:].has_prefix(b"\x89HDF\r\n\x1a\n") {
      return Hdf5(offset)
    }
    if offset > data.length() / 2 {
      break
    }
    offset = if offset == 0 { 512 } else { offset * 2 }
  }
  Unknown
}

///|
/// Numeric samples are flat in file order, last axis changing fastest.
/// Missing and out-of-range packed values are returned as None.
pub(all) struct Variable {
  axes : Array[String]
  shape : Array[Int32]
  source_units : String
  units : String
  scale_factor : Double
  add_offset : Double
  missing : Int32
  values : Array[Double?]
}

///|
fn numeric(data : Bytes, offset : Int32, kind : Int32) -> Double raise {
  match kind {
    1 => {
      let u = data[offset].to_int()
      (if u >= 128 { u - 256 } else { u }).to_double()
    }
    3 => {
      let u = data[offset].to_int() * 256 + data[offset + 1].to_int()
      (if u >= 32768 { u - 65536 } else { u }).to_double()
    }
    4 => be32(data, offset).to_double()
    5 => real32(data, offset)
    6 => real64(data, offset)
    _ => fail("expected numeric data")
  }
}

///|
fn unpack_coeff(
  data : Bytes,
  a : Attribute?,
  fallback : Double,
) -> Double raise {
  guard a is Some(x) else { return fallback }
  guard x.count == 1 && (x.kind == 5 || x.kind == 6) else {
    fail("expected a floating-point scalar")
  }
  let v = numeric(data, x.offset, x.kind)
  guard !v.is_nan() && !v.is_inf() else { fail("invalid packing coefficient") }
  v
}

///|
fn canonical_unit(name : String) -> String {
  match name {
    "kelvin" | "degrees_Kelvin" => "K"
    "degrees_Celsius" | "degC" | "Celsius" | "°C" => "degree_Celsius"
    "decibar" => "dbar"
    _ => name
  }
}

///|
fn unit_transform(source : String, units : String) -> (Double, Double) raise {
  let input = canonical_unit(source)
  let output = canonical_unit(units)
  if input == output {
    return (1.0, 0.0)
  }
  match (input, output) {
    ("K", "degree_Celsius") => (1.0, -273.15)
    ("degree_Celsius", "K") => (1.0, 273.15)
    ("dbar", "Pa") => (10000.0, 0.0)
    ("Pa", "dbar") => (0.0001, 0.0)
    ("m", "km") => (0.001, 0.0)
    ("km", "m") => (1000.0, 0.0)
    _ => fail("unsupported units conversion")
  }
}

///|
/// Apply declared limits and missing flags in the packed domain.
/// https://cfconventions.org/cf-conventions/cf-conventions.html#packed-data
priv struct Mask {
  missing : Array[Double]
  lower : Double?
  upper : Double?
}

///|
fn mask(data : Bytes, column : Column) -> Mask raise {
  let attributes = column.attributes
  let kind = column.kind
  let missing = []
  for key in ["_FillValue", "missing_value"] {
    if attributes.get(key) is Some(a) {
      guard a.kind == kind &&
        a.count >= 1 &&
        a.count <= 16 &&
        (key == "missing_value" || a.count == 1) else {
        fail("unsupported missing value")
      }
      let w = width(kind)
      for i in 0..<a.count {
        missing.push(numeric(data, a.offset + i * w, kind))
      }
    }
  }
  if !attributes.contains("_FillValue") {
    match kind {
      3 => missing.push(-32767.0)
      4 => missing.push(-2147483647.0)
      5 | 6 => missing.push(9.969209968386869e36)
      _ => () // Signed byte uses the full range without an explicit fill.
    }
  }
  fn limit(key : String, index : Int32, count : Int32) -> Double? raise {
    guard attributes.get(key) is Some(a) else { return None }
    guard a.kind == kind && a.count == count else {
      fail("invalid packed limit")
    }
    let x = numeric(data, a.offset + index * width(kind), kind)
    guard !x.is_nan() && !x.is_inf() else { fail("non-finite packed limit") }
    Some(x)
  }
  let (lower, upper) = if attributes.contains("valid_range") {
    guard !attributes.contains("valid_min") && !attributes.contains("valid_max") else {
      fail("conflicting validity limits")
    }
    (limit("valid_range", 0, 2), limit("valid_range", 1, 2))
  } else {
    (limit("valid_min", 0, 1), limit("valid_max", 0, 1))
  }
  if lower is Some(lo) && upper is Some(hi) && lo > hi {
    fail("reversed validity limits")
  }
  { missing, lower, upper, }
}

///|
/// Read a bounded 1D or 2D numeric variable from classic CDF-1/2.
/// Packing is opt-in here only. This does not apply Argo quality control.
/// Transform valid samples as (raw * scale_factor + add_offset), then
/// convert physical units. Unsupported metadata fails closed.
pub fn read_variable(
  data : Bytes,
  name : String,
  units~ : String = "",
) -> Variable raise {
  let file = parse_file(data, allow_packed=true)
  guard file.columns.get(name) is Some(c) &&
    c.kind != 2 &&
    c.axes.length() >= 1 &&
    c.axes.length() <= 2 &&
    !c.attributes.contains("_Unsigned") else {
    fail("expected a signed numeric vector or matrix")
  }
  let w = width(c.kind)
  let shape = c.axes.map(axis => file.sizes[axis])
  if c.record {
    shape[0] = file.records
  }
  let rows = shape[0]
  let cols = if shape.length() == 2 { shape[1] } else { 1 }
  guard rows > 0 && cols > 0 && rows <= 262144 / cols else {
    fail("empty or oversized array")
  }
  let stride = if c.record { file.record_stride } else { cols * w }
  let scale = c.attributes.get("scale_factor")
  let offset = c.attributes.get("add_offset")
  if scale is Some(s) && offset is Some(o) && s.kind != o.kind {
    fail("mixed packing types")
  }
  let scale_factor = unpack_coeff(data, scale, 1.0)
  guard scale_factor != 0 else { fail("zero scale factor") }
  let add_offset = unpack_coeff(data, offset, 0.0)
  let source_units = if c.attributes.contains("units") {
    attr(data, c, "units")
  } else {
    ""
  }
  let units = if units.is_empty() { source_units } else { units }
  let (factor, shift) = unit_transform(source_units, units)
  let bounds = mask(data, c)
  let values : Array[Double?] = []
  let mut missing = 0
  for i in 0..<rows {
    let start = c.offset + i * stride
    for j in 0..<cols {
      let x = numeric(data, start + j * w, c.kind)
      if x.is_nan() ||
        x.is_inf() ||
        bounds.missing.contains(x) ||
        (bounds.lower is Some(lo) && x < lo) ||
        (bounds.upper is Some(hi) && x > hi) {
        values.push(None)
        missing += 1
      } else {
        let y = (x * scale_factor + add_offset) * factor + shift
        guard !y.is_nan() && !y.is_inf() else { fail("conversion overflow") }
        values.push(Some(y))
      }
    }
  }
  {
    axes: c.axes,
    shape,
    source_units,
    units,
    scale_factor,
    add_offset,
    missing,
    values,
  }
}
