///|
test "probe signatures including HDF5 user blocks, without claiming validation" {
  assert_true(detect_container(b"CDF\x01") is Cdf1)
  assert_true(detect_container(b"CDF\x02") is Cdf2)
  assert_true(detect_container(b"CDF\x05") is Cdf5)
  let hdf = b"\x89HDF\r\n\x1a\n"
  for n in [0, 512, 1024, 4096] {
    let bytes = replace_at(Bytes::make(n + 8, 0), n, hdf)
    assert_true(detect_container(bytes) is Hdf5(k) && k == n)
    assert_true(detect_container(bytes[:n + 7].to_owned()) is Unknown)
    assert_true((Some(read_variable(bytes, "x")) catch { _ => None }) is None)
  }
  assert_true(
    detect_container(replace_at(Bytes::make(1536 + 8, 0), 1536, hdf)) is Unknown,
  )
  assert_true(detect_container(b"CDF\x03") is Unknown)
}

///|
test "CDF-1 and CDF-2 fixed and interleaved record arrays agree" {
  for wide in [false, true] {
    for profiles in [false, true] {
      let data = fixture(wide~, profiles~)
      let t = read_variable(data, "TEMP_ADJUSTED", units="K")
      assert_eq(t.axes, ["N_PROF", "N_LEVELS"])
      assert_eq(t.shape, [2, 5])
      assert_eq(t.source_units, "degree_Celsius")
      assert_eq(t.units, "K")
      assert_eq(t.missing, 0)
      for i, v in t.values {
        assert_true(v == Some(20.0 - i.to_double() + 273.15))
      }
      assert_eq(read_variable(data, "HISTORY_STEP").values, [Some(1.0)])
      assert_eq(read_variable(data, "LONGITUDE").values, [
        Some(179.0),
        Some(179.0),
      ])
      let p = read_variable(data, "PRES_ADJUSTED", units="Pa")
      assert_true(p.values[5] == Some(20000.0))
      let packed = fixture(wide~, profiles~, packed=true)
      let q = read_variable(packed, "PRES_ADJUSTED")
      assert_true((q.values[5].unwrap() - 0.02).abs() < 1.0e-8)
      must_reject(packed)
    }
  }
}

///|
/// A single record field with three packed shorts per row. Rows have
/// no padding although the header's vsize rounds up to eight bytes.
fn packed_matrix() -> Bytes {
  fn header(begin : Int32) -> Bytes {
    let b = @buffer.Buffer()
    b.write_bytesview(b"CDF\x01")
    for n in [2, 10, 2] {
      b.write_int_be(n)
    }
    named(b, "time")
    b.write_int_be(0)
    named(b, "x")
    for n in [3, 0, 0, 11, 1] {
      b.write_int_be(n)
    }
    named(b, "T")
    for n in [2, 0, 1, 12, 6] {
      b.write_int_be(n)
    }
    for
      (key, raw) in [
        ("_FillValue", b"\xfc\x19"),
        ("missing_value", b"\xfd\xd5\xff\xd4"),
        ("valid_range", b"\xff\x9c\x00\x64"),
      ] {
      named(b, key)
      b.write_int_be(3)
      b.write_int_be(raw.length() / 2)
      put(b, raw)
    }
    for (key, value) in [("scale_factor", 0.1), ("add_offset", 273.15)] {
      named(b, key)
      b.write_int_be(6)
      b.write_int_be(1)
      b.write_double_be(value)
    }
    named(b, "units")
    b.write_int_be(2)
    named(b, "K")
    for n in [3, 8, begin] {
      b.write_int_be(n)
    }
    b.to_bytes()
  }
  let b = @buffer.Buffer()
  b.write_bytesview(header(header(0).length()))
  b.write_bytesview(b"\xff\x9c\x00\x00\x00\x32\x00\x65\xfc\x19\xff\xd4")
  b.to_bytes()
}

///|
test "mask packed values before scale, offset and unit conversion" {
  let bytes = packed_matrix()
  let v = read_variable(bytes, "T", units="degree_Celsius")
  assert_eq(v.shape, [2, 3])
  assert_eq(v.missing, 3)
  assert_eq(v.values, [Some(-10.0), Some(0.0), Some(5.0), None, None, None])
  let c = parse_file(bytes, allow_packed=true).columns["T"]
  let sentinels = replace_at(bytes, c.offset, b"\xfc\x19\xfd\xd5\xff\xd4")
  let wide = replace_at(
    sentinels,
    c.attributes["valid_range"].offset,
    b"\x80\x00\x7f\xff",
  )
  assert_eq(read_variable(wide, "T").missing, 5)
  assert_true(numeric(b"\x80", 0, 1) == -128)
  assert_true(numeric(b"\xff\xff", 0, 3) == -1)
  assert_true(numeric(int_bytes(-2147483647), 0, 4) == -2147483647)
}

///|
test "reject incompatible units, nonnumeric variables and malformed packing" {
  let bytes = packed_matrix()
  let c = parse_file(bytes, allow_packed=true).columns["T"]
  let scale = c.attributes["scale_factor"].offset
  let limits = c.attributes["valid_range"].offset
  for
    bad in [
      bytes[:bytes.length() - 1].to_owned(),
      replace_at(bytes, scale, doubles([0])),
      replace_at(bytes, scale, doubles([1.0 / 0.0])),
      replace_at(bytes, scale, doubles([1.0e308])),
      replace_at(bytes, limits, b"\x00\x01\x00\x00"),
      replace_at(bytes, limits - 8, int_bytes(1)),
      replace_at(bytes, 4, int_bytes(1000000)),
    ] {
    assert_true((Some(read_variable(bad, "T")) catch { _ => None }) is None)
  }
  assert_true(
    (Some(read_variable(bytes, "T", units="m")) catch { _ => None }) is None,
  )
  assert_true(
    (Some(read_variable(fixture(), "DIRECTION")) catch { _ => None }) is None,
  )
  assert_true(
    (Some(read_variable(bytes, "unknown")) catch { _ => None }) is None,
  )
}

///|
test "non-finite raw samples are missing, with original positions retained" {
  let bytes = fixture()
  let c = parse_file(bytes).columns["PRES_ADJUSTED"]
  let data = replace_at(bytes, c.offset, floats([99999, 0.0 / 0.0, 1.0 / 0.0]))
  let v = read_variable(data, "PRES_ADJUSTED")
  assert_true(v.missing == 3 && v.values is [None, None, None, Some(30.0), ..])
}

///|
test "temperature aliases preserve a scale exactly and shift only across scales" {
  let celsius = ["degree_Celsius", "degrees_Celsius", "degC", "Celsius", "°C"]
  let kelvin = ["K", "kelvin", "degrees_Kelvin"]
  for names in [celsius, kelvin] {
    for source in names {
      for target in names {
        assert_eq(unit_transform(source, target), (1.0, 0.0))
      }
    }
  }
  for c in celsius {
    for k in kelvin {
      assert_eq(unit_transform(c, k), (1.0, 273.15))
      assert_eq(unit_transform(k, c), (1.0, -273.15))
    }
  }
  let data = fixture(wide=false, profiles=true)
  let t = read_variable(data, "TEMP_ADJUSTED", units="degrees_Celsius")
  assert_eq(t.source_units, "degree_Celsius")
  assert_eq(t.units, "degrees_Celsius")
  assert_eq(t.values, read_variable(data, "TEMP_ADJUSTED").values)
  assert_true((Some(unit_transform("°C", "Pa")) catch { _ => None }) is None)
}
