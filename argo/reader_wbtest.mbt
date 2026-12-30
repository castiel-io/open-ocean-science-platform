// A synthetic two-profile file built in memory. Integer axis IDs refer to
// the dimension order in fixture(). Either N_HISTORY or N_PROF is unlimited.

///|
priv struct Field {
  name : String
  kind : Int32
  axes : Array[Int32]
  raw : Bytes
  unit : String
}

///|
fn int_bytes(n : Int32) -> Bytes {
  let b = @buffer.Buffer()
  b.write_int_be(n)
  b.to_bytes()
}

///|
fn doubles(xs : Array[Double]) -> Bytes {
  let b = @buffer.Buffer()
  for x in xs {
    b.write_double_be(x)
  }
  b.to_bytes()
}

///|
fn floats(xs : Array[Double]) -> Bytes {
  let b = @buffer.Buffer()
  for x in xs {
    b.write_float_be(Float::from_double(x))
  }
  b.to_bytes()
}

///|
fn put(b : @buffer.Buffer, raw : Bytes) -> Unit {
  b.write_bytesview(raw)
  while b.length() % 4 != 0 {
    b.write_byte(0)
  }
}

///|
fn named(b : @buffer.Buffer, s : String) -> Unit {
  let raw = @utf8.encode(s)
  b.write_int_be(raw.length())
  put(b, raw)
}

///|
fn fixed_string(s : String, n : Int32) -> Bytes {
  let b = @buffer.Buffer()
  b.write_string_utf8(s)
  while b.length() < n {
    b.write_byte(b' ')
  }
  b.to_bytes()
}

///|
fn fixture(
  packed~ : Bool = false,
  wide~ : Bool = false,
  profiles~ : Bool = false,
  oxygen~ : Bool = false,
  optical~ : Bool = false,
  bio~ : Bool = false,
) -> Bytes {
  let dims = [
    ("N_PROF", if profiles { 0 } else { 2 }),
    ("N_LEVELS", 5),
    ("STRING4", 4),
    ("STRING8", 8),
    ("STRING16", 16),
    ("STRING256", 256),
    ("DATE_TIME", 14),
    ("N_HISTORY", if profiles { 1 } else { 0 }),
  ]
  let fields : Array[Field] = []
  fn add(
    name : String,
    kind : Int32,
    axes : Array[Int32],
    raw : Bytes,
    unit : String,
  ) -> Unit {
    fields.push({ name, kind, axes, raw, unit, })
  }
  add("DATA_TYPE", 2, [4], fixed_string("Argo profile", 16), "")
  add("FORMAT_VERSION", 2, [2], b"3.1 ", "")
  add("REFERENCE_DATE_TIME", 2, [6], b"19500101000000", "")
  add("PLATFORM_NUMBER", 2, [0, 3], b"1234567 1234567 ", "")
  add("CYCLE_NUMBER", 4, [0], b"\x00\x00\x00\x00\x00\x00\x00\x00", "")
  add("DATA_MODE", 2, [0], b"DD", "")
  add("DIRECTION", 2, [0], b"AA", "")
  let schemes = @buffer.Buffer()
  schemes.write_bytesview(fixed_string("Primary sampling: discrete", 256))
  schemes.write_bytesview(fixed_string("Secondary sampling: discrete", 256))
  add("VERTICAL_SAMPLING_SCHEME", 2, [0, 5], schemes.to_bytes(), "")
  add("LATITUDE", 6, [0], doubles([-10, -10]), "degree_north")
  add("LONGITUDE", 6, [0], doubles([179, 179]), "degree_east")
  add(
    "JULD",
    6,
    [0],
    doubles([18000.25, 18000.25]),
    "days since 1950-01-01 00:00:00 UTC",
  )
  add("POSITION_QC", 2, [0], b"11", "")
  add("JULD_QC", 2, [0], b"81", "")
  for
    (name, unit, values) in [
      ("PRES_ADJUSTED", "decibar", [0.0, 10, 20, 30, 40, 2, 4, 6, 8, 10]),
      (
        "TEMP_ADJUSTED",
        "degree_Celsius",
        [20.0, 19, 18, 17, 16, 15, 14, 13, 12, 11],
      ),
      ("PSAL_ADJUSTED", "psu", [35.0, 35, 35, 35, 35, 32, 32, 32, 32, 32]),
    ] {
    add(name, 5, [0, 1], floats(values), unit)
    add(name + "_QC", 2, [0, 1], b"1111111111", "")
    add(name + "_ERROR", 5, [0, 1], floats(Array::make(10, 0.125)), unit)
  }
  if bio {
    dims.push(("STRING32", 32))
    dims.push(("STRING64", 64))
    dims.push(("N_PARAM", 3))
    fields[0] = {
      ..fields[0],
      axes: [8],
      raw: fixed_string("B-Argo profile", 32),
    }
    let names = @buffer.Buffer()
    for name in ["PRES", "NITRATE", "", "DOXY", "PRES", "PH_IN_SITU_TOTAL"] {
      names.write_bytesview(fixed_string(name, 64))
    }
    add("STATION_PARAMETERS", 2, [0, 10, 9], names.to_bytes(), "")
    add("PARAMETER_DATA_MODE", 2, [0, 10], b"RD ARD", "")
    add(
      "PRES",
      5,
      [0, 1],
      floats([0, 5, 15, 20, 30, 0, 10, 20, 30, 40]),
      "decibar",
    )
    add(
      "NITRATE_ADJUSTED_ERROR",
      5,
      [0, 1],
      floats([1.1, 1.1, 1.2, 1.3, 1.6, 99999, 99999, 99999, 99999, 99999]),
      "micromole/kg",
    )
    add(
      "PH_IN_SITU_TOTAL_ADJUSTED_ERROR",
      5,
      [0, 1],
      floats([99999, 99999, 99999, 99999, 99999, 1.1, 1.2, 1.3, 1.4, 1.5]),
      "dimensionless",
    )
    add("PH_IN_SITU_TOTAL_ADJUSTED_QC", 2, [0, 1], b"     11131", "")
    add(
      "DOXY_ADJUSTED_ERROR",
      5,
      [0, 1],
      floats([99999, 99999, 99999, 99999, 99999, 1, 2, 3, 4, 5]),
      "micromole/kg",
    )
  }
  if oxygen || optical {
    dims[0] = ("N_PROF", 1)
    dims.push(("STRING32", 32))
    dims.push(("STRING64", 64))
    dims.push(("N_PARAM", 5))
    fields[0] = {
      name: "DATA_TYPE",
      kind: 2,
      axes: [8],
      raw: fixed_string("Argo synthetic profile", 32),
      unit: "",
    }
    fields[1] = { ..fields[1], raw: b"1.0 ", }
    for i, field in fields {
      if field.axes[0] == 0 {
        fields[i] = {
          ..field,
          raw: field.raw[:field.raw.length() / 2].to_owned(),
        }
      }
    }
    let names = @buffer.Buffer()
    let sensor = if optical { "DOWNWELLING_PAR" } else { "DOXY" }
    for name in [sensor, "CHLA", "PRES", "PSAL", "TEMP"] {
      names.write_bytesview(fixed_string(name, 64))
    }
    add("STATION_PARAMETERS", 2, [0, 10, 9], names.to_bytes(), "")
    add("PARAMETER_DATA_MODE", 2, [0, 10], b"DRDDD", "")
    let unit = if optical { "microMoleQuanta/m^2/sec" } else { "micromole/kg" }
    add("CHLA", 5, [0, 1], floats([8, 99999, 9, 2, 3]), "mg/m3")
    add("CHLA_QC", 2, [0, 1], b"3 333", "")
    add("CHLA_dPRES", 5, [0, 1], floats([0, 99999, 0, 0, 0]), "decibar")
    add("CHLA_ADJUSTED", 5, [0, 1], floats([1, 99999, 0, 1, 2]), "mg/m3")
    add("CHLA_ADJUSTED_QC", 2, [0, 1], b"1 111", "")
    add(
      "CHLA_ADJUSTED_ERROR",
      5,
      [0, 1],
      floats([0.5, 99999, 1, 1, 1]),
      "mg/m3",
    )
    add(sensor, 5, [0, 1], floats([99, 99999, 20, 40, 90]), unit)
    add(sensor + "_QC", 2, [0, 1], b"3 333", "")
    add(sensor + "_dPRES", 5, [0, 1], floats([0, 99999, 0, 0, 0]), "decibar")
    add(
      sensor + "_ADJUSTED",
      5,
      [0, 1],
      floats([110, 99999, 21, 99999, 96]),
      unit,
    )
    add(sensor + "_ADJUSTED_QC", 2, [0, 1], b"1 141", "")
    add(
      sensor + "_ADJUSTED_ERROR",
      5,
      [0, 1],
      floats([2, 99999, 2, 99999, 2]),
      unit,
    )
  }
  add("HISTORY_STEP", 4, [7], int_bytes(1), "")
  let records = if profiles { 2 } else { 1 }
  fn record(col : Field) -> Bool {
    col.axes[0] == (if profiles { 0 } else { 7 })
  }
  let mut fixed = 0
  for col in fields {
    if !record(col) {
      fixed += padded(col.raw.length())
    }
  }
  fn header(start : Int32) -> Bytes {
    let b = @buffer.Buffer()
    b.write_bytesview(if wide { b"CDF\x02" } else { b"CDF\x01" })
    b.write_int_be(records)
    b.write_int_be(10)
    b.write_int_be(dims.length())
    for (key, n) in dims {
      named(b, key)
      b.write_int_be(n)
    }
    b.write_int_be(0)
    b.write_int_be(0)
    b.write_int_be(11)
    b.write_int_be(fields.length())
    let mut next = start
    let mut slab = start + fixed
    for col in fields {
      named(b, col.name)
      b.write_int_be(col.axes.length())
      for dim in col.axes {
        b.write_int_be(dim)
      }
      let units = col.unit != ""
      let temp = col.name == "TEMP_ADJUSTED"
      let has_scale = packed && col.name == "PRES_ADJUSTED"
      b.write_int_be(12)
      b.write_int_be(
        1 +
        (if units { 1 } else { 0 }) +
        (if temp { 1 } else { 0 }) +
        (if has_scale { 1 } else { 0 }),
      )
      named(b, "_FillValue")
      b.write_int_be(col.kind)
      b.write_int_be(1)
      match col.kind {
        2 => put(b, b" ")
        4 => b.write_int_be(99999)
        5 => b.write_float_be(99999)
        _ => b.write_double_be(if col.name == "JULD" { 999999 } else { 99999 })
      }
      if units {
        named(b, "units")
        b.write_int_be(2)
        named(b, col.unit)
      }
      if temp {
        named(b, "long_name")
        b.write_int_be(2)
        named(b, "ITS-90")
      }
      if has_scale {
        named(b, "scale_factor")
        b.write_int_be(5)
        b.write_int_be(1)
        b.write_float_be(0.01)
      }
      b.write_int_be(col.kind)
      let size = padded(
        col.raw.length() / (if record(col) { records } else { 1 }),
      )
      b.write_int_be(size)
      if wide {
        b.write_int_be(0)
      }
      if record(col) {
        b.write_int_be(slab)
        slab += size
      } else {
        b.write_int_be(next)
        next += size
      }
    }
    b.to_bytes()
  }
  let bytes = @buffer.Buffer()
  bytes.write_bytesview(header(header(0).length()))
  for field in fields {
    if !record(field) {
      put(bytes, field.raw)
    }
  }
  for i in 0..<records {
    for field in fields {
      if record(field) {
        let n = field.raw.length() / records
        put(bytes, field.raw[i * n:(i + 1) * n].to_owned())
      }
    }
  }
  bytes.to_bytes()
}

///|
fn replace_at(src : Bytes, pos : Int32, value : Bytes) -> Bytes {
  Bytes::makei(src.length(), fn(i) {
    if i >= pos && i < pos + value.length() {
      value[i - pos]
    } else {
      src[i]
    }
  })
}

///|
fn must_reject(raw : Bytes) -> Unit raise {
  let error = try {
    ignore(read(raw))
    false
  } catch {
    _ => true
  }
  assert_true(error)
}

///|
test "fixed fields, two separate casts, cycle zero and estimated time" {
  let a = read(fixture())
  assert_eq(a.length(), 2)
  assert_eq(a[0].wmo, "1234567")
  assert_eq(a[0].cycle, 0)
  assert_eq(a[0].time_qc, 8)
  assert_eq(a[0].position_qc, 1)
  assert_eq(a[0].direction, "A")
  assert_eq(a[0].scheme, "Primary sampling")
  assert_eq(a[1].scheme, "Secondary sampling")
  assert_eq(a[0].juld, 18000.25)
  assert_eq(a[0].lat, -10.0)
  assert_eq(a[0].lon, 179.0)
  assert_eq(a[0].levels[4].p_dbar, 40.0)
  assert_eq(a[0].levels[2].t90_c, 18.0)
  assert_eq(a[1].levels[0].sp, 32.0)
  assert_eq(a[1].levels[0].sp_error, 0.125)
}

///|
test "rejection reasons preserve original slots and profile boundaries" {
  let b = fixture()
  let v = parse_file(b).columns
  let a = replace_at(b, v["PSAL_ADJUSTED"].offset, floats([99999]))
  let c = replace_at(a, v["PRES_ADJUSTED_QC"].offset + 1, b"2")
  let d = replace_at(c, v["TEMP_ADJUSTED"].offset + 8, floats([0.0 / 0.0]))
  let e = replace_at(d, v["PSAL_ADJUSTED_ERROR"].offset + 12, floats([-1]))
  let f = replace_at(e, v["TEMP_ADJUSTED_QC"].offset + 5, b"44444")
  let profiles = read(f)
  assert_eq(profiles[0].levels.length(), 1)
  assert_eq(profiles[0].levels[0].index, 4)
  assert_eq(profiles[0].rejected.map(r => r.reason), [
    "missing", "qc", "range", "uncertainty",
  ])
  assert_eq(profiles[0].rejected.map(r => r.index), [0, 1, 2, 3])
  assert_eq(profiles[1].status, "no_eligible_data")
  assert_eq(profiles[1].levels.length(), 0)
  assert_eq(profiles[1].rejected.length(), 5)
}

///|
test "skip non-delayed or poorly located casts without fallback" {
  let b = fixture()
  let v = parse_file(b).columns
  for
    (name, value, expected) in [
      ("DATA_MODE", b"R", "excluded_mode"),
      ("DATA_MODE", b"A", "excluded_mode"),
      ("LATITUDE", doubles([91]), "excluded_location_time"),
      ("LONGITUDE", doubles([0.0 / 0.0]), "excluded_location_time"),
      ("POSITION_QC", b"8", "excluded_location_time"),
      ("JULD_QC", b"4", "excluded_location_time"),
      ("JULD", doubles([999999]), "excluded_location_time"),
    ] {
    let ps = read(replace_at(b, v[name].offset, value))
    assert_eq(ps[0].status, expected)
    assert_eq(ps[0].levels.length(), 0)
    assert_eq(ps[1].levels.length(), 5)
  }
}

///|
test "invalid metadata and repeated or decreasing pressure fail closed" {
  let b = fixture()
  let v = parse_file(b).columns
  for
    (name, value) in [
      ("PLATFORM_NUMBER", b"X"),
      ("PLATFORM_NUMBER", b"0000000 "),
      ("VERTICAL_SAMPLING_SCHEME", Bytes::make(256, b' ')),
      ("CYCLE_NUMBER", int_bytes(99999)),
      ("DIRECTION", b"U"),
      ("DATA_MODE", b"Z"),
      ("FORMAT_VERSION", b"2"),
      ("REFERENCE_DATE_TIME", b"1970"),
      ("PRES_ADJUSTED", floats([10, 10])),
      ("PRES_ADJUSTED", floats([15, 10])),
    ] {
    must_reject(replace_at(b, v[name].offset, value))
  }
  let attr = v["TEMP_ADJUSTED"].attributes
  must_reject(replace_at(b, attr["_FillValue"].offset, floats([0])))
  must_reject(replace_at(b, attr["units"].offset, b"x"))
  must_reject(replace_at(b, attr["long_name"].offset, b"x"))
  must_reject(fixture(packed=true))
}

///|
test "truncation, malformed layout and excessive counts are rejected" {
  let b = fixture()
  for end in [0, 1, 3, 4, 8, 11, 19, 101, 1000, b.length() - 4, b.length() - 1] {
    must_reject(b[:end].to_owned())
  }
  for
    (offset, bad) in [
      (0, 0),
      (4, -1),
      (4, 1000000),
      (8, 12),
      (12, 65),
      (16, 257),
      (28, 17),
      (28, 0),
    ] {
    must_reject(replace_at(b, offset, int_bytes(bad)))
  }
  let fields = parse_file(b).columns
  let header = fields["DATA_TYPE"].offset
  must_reject(replace_at(b, header - 4, int_bytes(header)))
  must_reject(replace_at(b, header - 8, int_bytes(0)))
  must_reject(replace_at(b, header - 12, int_bytes(7)))
}

///|
test "axis and layout damage cannot redirect fields into the header or other variables" {
  let b = fixture()
  guard b.find(b"PRES_ADJUSTED") is Some(p) else { fail("test setup") }
  // The first occurrence is the variable name. Its 13 bytes take 16 aligned bytes.
  must_reject(replace_at(b, p + 16, int_bytes(17)))
  must_reject(replace_at(b, p + 20, int_bytes(8)))
  must_reject(replace_at(b, p + 24, int_bytes(7)))
  must_reject(replace_at(b, p + 24, int_bytes(0)))
  must_reject(replace_at(b, p + 13, b"X"))
  must_reject(replace_at(b, p, b"TEMP_ADJUSTED"))
  let h = parse_file(b).columns["DATA_TYPE"].offset
  must_reject(replace_at(b, h - 4, int_bytes(h + 1)))
  must_reject(replace_at(b, h - 4, int_bytes(0)))
  must_reject(replace_at(b, 28, int_bytes(16)))
  must_reject(replace_at(b, 44, int_bytes(10001)))
}

///|
test "nonfinite input, uncertainty flags and loss of sampling continuity" {
  let b = fixture()
  let columns = parse_file(b).columns
  for
    (name, n, reason) in [
      ("PRES_ADJUSTED", -1.0, "range"),
      ("TEMP_ADJUSTED", 1.0 / 0.0, "range"),
      ("PSAL_ADJUSTED", 99999.0, "missing"),
      ("PRES_ADJUSTED_ERROR", 99999.0, "uncertainty"),
      ("TEMP_ADJUSTED_ERROR", 0.0 / 0.0, "uncertainty"),
      ("PSAL_ADJUSTED_ERROR", 1.0 / 0.0, "uncertainty"),
    ] {
    let p = read(replace_at(b, columns[name].offset + 8, floats([n])))[0]
    assert_eq(p.levels.map(r => r.index), [0, 1, 3, 4])
    assert_eq(p.rejected[0].index, 2)
    assert_eq(p.rejected[0].reason, reason)
  }
  let down = read(replace_at(b, columns["DIRECTION"].offset, b"DD"))
  assert_eq(down[0].direction, "D")
  let skip = replace_at(b, columns["PRES_ADJUSTED_QC"].offset + 2, b"4")
  must_reject(
    replace_at(skip, columns["PRES_ADJUSTED"].offset + 12, floats([5])),
  )
}

///|
test "classic and 64-bit offsets decode contiguous and interleaved profile arrays" {
  for wide in [false, true] {
    for profiles in [false, true] {
      let data = fixture(wide~, profiles~)
      let f = parse_file(data)
      assert_eq(f.sizes["N_PROF"], 2)
      assert_eq(f.profile_stride > 0, profiles)
      let casts = read(data)
      assert_eq(casts.length(), 2)
      assert_eq(casts.map(c => c.time_qc), [8, 1])
      assert_eq(casts.map(c => c.scheme), [
        "Primary sampling", "Secondary sampling",
      ])
      assert_eq(casts.map(c => c.levels.length()), [5, 5])
      assert_eq(casts[0].levels[4].sp, 35.0)
      assert_eq(casts[1].levels[1].sp, 32.0)
      assert_eq(casts[1].levels[2].p_dbar, 6.0)
      assert_eq(casts[1].levels[4].t90_c, 11.0)
      assert_eq(casts[1].levels[1].p_error, 0.125)
      assert_eq(casts[1].lon, 179.0)
      assert_eq(casts[1].juld, 18000.25)
    }
  }
}

///|
test "profile records use the padded slab stride for QC, errors and metadata" {
  let b = fixture(wide=true, profiles=true)
  let f = parse_file(b)
  let stride = f.profile_stride
  let v = f.columns
  let a = replace_at(b, v["PRES_ADJUSTED_QC"].offset + stride + 2, b"4")
  let c = replace_at(
    a,
    v["TEMP_ADJUSTED_ERROR"].offset + stride + 4,
    floats([-1.0]),
  )
  let d = replace_at(c, v["CYCLE_NUMBER"].offset + stride, int_bytes(10))
  let e = replace_at(d, v["LATITUDE"].offset + stride, doubles([21.0]))
  let ps = read(e)
  assert_eq(ps[0].cycle, 0)
  assert_eq(ps[0].lat, -10.0)
  assert_eq(ps[0].levels.length(), 5)
  assert_eq(ps[1].cycle, 10)
  assert_eq(ps[1].lat, 21.0)
  assert_eq(ps[1].levels.map(x => x.index), [0, 3, 4])
  assert_eq(ps[1].rejected.map(x => x.reason), ["uncertainty", "qc"])
  must_reject(replace_at(b, v["PRES_ADJUSTED"].offset + stride, floats([8, 8])))
}

///|
test "reject high offset words, truncated offsets and damaged record slabs" {
  for profiles in [true, false] {
    let b = fixture(wide=true, profiles~)
    let f = parse_file(b)
    let end = f.columns["DATA_TYPE"].offset
    for n in [-1, 1, 1073741824] {
      must_reject(replace_at(b, end - 8, int_bytes(n)))
    }
    for n in [-1, 0, 1, LIMIT, LIMIT + 1] {
      must_reject(replace_at(b, end - 4, int_bytes(n)))
    }
    for n in [end - 8, end - 4, end - 1, b.length() - 1] {
      must_reject(b[:n].to_owned())
    }
    must_reject(replace_at(b, 3, b"\x05"))
  }
  for wide in [true, false] {
    let b = fixture(wide~, profiles=true)
    for count in [0, 1, 3, 17, -1, 16777216] {
      must_reject(replace_at(b, 4, int_bytes(count)))
    }
    let f = parse_file(b)
    let last = f.columns["PSAL_ADJUSTED_ERROR"]
    guard b.find(b"HISTORY_STEP") is Some(tail) else { fail("fixture") }
    must_reject(replace_at(b, tail - 8, int_bytes(last.offset + 4)))
    must_reject(fixture(wide~, profiles=true, packed=true))
  }
}

///|
test "S-profile oxygen uses delayed adjusted data and distinguishes CTD-only slots" {
  for wide in [false, true] {
    let b = fixture(oxygen=true, wide~)
    let cols = parse_file(b).columns
    let a = read_oxygen(replace_at(b, cols["TEMP_ADJUSTED_QC"].offset, b"8"))
    assert_eq(a.wmo, "1234567")
    assert_eq(a.unsampled, 1)
    assert_eq(a.levels.map(x => x.water.index), [0, 2, 4])
    assert_eq(a.levels[0].temp_qc, 8)
    assert_eq(a.levels[0].doxy_umol_kg, 110.0)
    assert_eq(a.rejected[0].index, 3)
    assert_eq(a.rejected[0].reason, "doxy_missing")
    for
      (key, value, why) in [
        ("DOXY_QC", b"39", "doxy_missing"),
        ("DOXY_ADJUSTED_QC", b"8", "doxy_qc"),
        ("DOXY_ADJUSTED_ERROR", floats([99999]), "doxy_uncertainty"),
        ("DOXY_ADJUSTED", floats([-0.1]), "doxy_range"),
        ("DOXY_dPRES", floats([0.1]), "doxy_pressure"),
        ("PSAL_ADJUSTED_QC", b"4", "qc"),
        ("PRES_ADJUSTED_QC", b"8", "qc"),
      ] {
      let r = read_oxygen(replace_at(b, cols[key].offset, value))
      assert_eq(r.rejected.length(), 2)
      assert_eq(r.rejected[0].reason, why)
      assert_eq(r.unsampled + r.levels.length() + r.rejected.length(), r.slots)
    }
  }
}

///|
test "reject wrong units, duplicate or non-delayed parameters and pressure reversal" {
  let b = fixture(oxygen=true)
  let cols = parse_file(b).columns
  for
    bad in [
      fixture(),
      replace_at(b, cols["PARAMETER_DATA_MODE"].offset, b"A"),
      replace_at(b, cols["STATION_PARAMETERS"].offset + 64, b"DOXY"),
      replace_at(b, cols["STATION_PARAMETERS"].offset, b"CHLA"),
      replace_at(
        b,
        cols["DOXY_ADJUSTED"].attributes["units"].offset,
        b"millimole/kg",
      ),
      replace_at(b, cols["PRES_ADJUSTED"].offset, floats([21])),
      replace_at(b, cols["POSITION_QC"].offset, b"4"),
    ] {
    let failed = try {
      ignore(read_oxygen(bad))
      false
    } catch {
      _ => true
    }
    assert_true(failed)
  }
}

///|
test "CHLA uses its own mode, adjusted uncertainty, QC and pressure" {
  for wide in [false, true] {
    let b = fixture(oxygen=true, wide~)
    let cols = parse_file(b).columns
    let raw = read_oxygen(b).chlorophyll.unwrap()
    assert_eq(raw.mode, "R")
    assert_true(raw.paired.is_empty())
    let d = replace_at(b, cols["PARAMETER_DATA_MODE"].offset + 1, b"D")
    let c = read_oxygen(d).chlorophyll.unwrap()
    assert_eq(c.unsampled, Some(1))
    assert_eq(c.rows(), [[0, 1, 0.5], [2, 0, 1], [4, 2, 1]])
    assert_eq(c.rejected[0].reason, "unpaired_oxygen")
    for
      (key, value, why) in [
        ("CHLA_ADJUSTED", floats([99999]), "chla_missing"),
        ("CHLA_ADJUSTED", floats([-0.01]), "chla_range"),
        ("CHLA_ADJUSTED_QC", b"8", "chla_qc"),
        ("CHLA_ADJUSTED_ERROR", floats([99999]), "chla_uncertainty"),
        ("CHLA_dPRES", floats([0.1]), "chla_pressure"),
      ] {
      let p = read_oxygen(replace_at(d, cols[key].offset, value))
      assert_eq(p.levels.length(), 3)
      assert_eq(p.chlorophyll.unwrap().rejected[0].reason, why)
    }
  }
}

///|
test "PAR independently screens delayed sensors, displaced and interpolated levels" {
  for wide in [false, true] {
    let b = fixture(optical=true, wide~)
    let cols = parse_file(b).columns
    let p = read_radiometry(b)
    assert_eq(p.par.unsampled, 1)
    assert_eq(p.par.samples.map(r => r[0]), [0.0, 2, 4])
    assert_eq(p.par.samples.map(r => r[5]), [0.0, 0, 1])
    assert_true(p.chla is None)
    let both = replace_at(b, cols["PARAMETER_DATA_MODE"].offset, b"DD")
    assert_eq(read_radiometry(both).chla.unwrap().samples.length(), 4)
    for
      (field, value, reason) in [
        ("DOWNWELLING_PAR_ADJUSTED_ERROR", floats([110]), "below_error"),
        ("DOWNWELLING_PAR_dPRES", floats([-0.51]), "displacement"),
        ("DOWNWELLING_PAR_ADJUSTED_QC", b"8", "interpolated"),
        ("PRES_ADJUSTED_QC", b"8", "pressure"),
      ] {
      let c = read_radiometry(replace_at(both, cols[field].offset, value))
      assert_eq(c.par.rejected[0].reason, reason)
      assert_eq(
        c.par.samples[0][5],
        if reason == "interpolated" {
          0.0
        } else {
          1.0
        },
      )
    }
    for
      bad in [
        fixture(oxygen=true),
        replace_at(b, cols["PARAMETER_DATA_MODE"].offset, b"A"),
        replace_at(
          b,
          cols["DOWNWELLING_PAR_ADJUSTED"].attributes["units"].offset,
          b"X",
        ),
        replace_at(b, cols["DOWNWELLING_PAR_ADJUSTED_QC"].offset, b"4 444"),
      ] {
      let rejected = try {
        ignore(read_radiometry(bad))
        false
      } catch {
        _ => true
      }
      assert_true(rejected)
    }
  }
}

///|
test "pH uncertainty screen uses station names, separate groups and exact pressure" {
  for wide in [false, true] {
    let b = fixture(bio=true, wide~)
    let r = check_ph_error(b)
    assert_eq(r.profile, 1)
    assert_eq(r.oxygen_mode, "A")
    assert_eq(r.ph_qc1, 4)
    assert_eq(r.formula_matches, 5)
    assert_eq(r.nitrate_pairs, 3)
    assert_eq(r.nitrate_identical, 2)
    assert_eq(r.status, "suspect_nitrate_formula")
    let v = parse_file(b).columns
    let no3 = replace_at(b, v["PARAMETER_DATA_MODE"].offset, b"RR ")
    assert_eq(check_ph_error(no3).nitrate_pairs, 0)
  }
}

///|
test "pH check separates missing pairs, constant coincidences and ordinary uncertainties" {
  let b = fixture(bio=true)
  let v = parse_file(b).columns
  let ph = v["PH_IN_SITU_TOTAL_ADJUSTED_ERROR"].offset + 20
  let o = v["DOXY_ADJUSTED_ERROR"].offset + 20
  // Perturb only the first pair on either side of the 1e-6 tolerance.
  let close = check_ph_error(replace_at(b, ph, floats([1.1000005])))
  assert_eq(close.formula_matches, 5)
  assert_eq(close.status, "suspect_nitrate_formula")
  let outside = check_ph_error(replace_at(b, ph, floats([1.100002])))
  assert_eq(outside.formula_matches, 4)
  assert_eq(outside.status, "no_pattern")
  let good = replace_at(b, ph, floats([0.02, 0.02, 0.02, 0.02, 1.5]))
  assert_eq(check_ph_error(good).status, "no_pattern")
  let empty = replace_at(b, ph, floats(Array::make(5, 99999)))
  assert_eq(check_ph_error(empty).max_abs_residual, None)
  let missing = check_ph_error(replace_at(b, o, floats([99999])))
  assert_eq(missing.missing_oxygen, 1)
  assert_eq(missing.status, "insufficient")
  let flat = replace_at(
    replace_at(b, ph, floats(Array::make(5, 1.1))),
    o,
    floats(Array::make(5, 1)),
  )
  assert_eq(check_ph_error(flat).status, "insufficient")
  assert_eq(ph_error_status(6, 5, 0.001), "partial_match")
  assert_eq(ph_error_status(5, 5, 0.0009), "insufficient")
}

///|
test "pH metadata check rejects incompatible groups and error encodings" {
  let b = fixture(bio=true)
  let v = parse_file(b).columns
  let ph = v["PH_IN_SITU_TOTAL_ADJUSTED_ERROR"]
  for
    bad in [
      fixture(oxygen=true),
      replace_at(b, v["CYCLE_NUMBER"].offset, int_bytes(9)),
      replace_at(b, v["PARAMETER_DATA_MODE"].offset + 5, b"R"),
      replace_at(b, v["PRES"].offset + 4, floats([0])),
      replace_at(b, ph.attributes["units"].offset, b"X"),
      replace_at(b, ph.offset + 20, floats([-1])),
      replace_at(b, ph.offset + 20, int_bytes(0x7fc00000)),
    ] {
    let rejected = try {
      ignore(check_ph_error(bad))
      false
    } catch {
      _ => true
    }
    assert_true(rejected)
  }
}
