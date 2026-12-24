///|
let columns = "file,date,latitude,longitude,ocean,profiler_type,institution,date_update"

///|
fn example(
  code : String,
  date : String,
  coords : String,
  id~ : String = "12345",
  mode~ : String = "D",
) -> String {
  "demo/\{id}/profiles/\{mode}\{id}_\{code}.nc,\{date},\{coords},P,123,XX,20240401120000"
}

///|
fn directory() -> Bytes {
  @utf8.encode(
    [
      "# Synthetic directory",
      columns,
      example("002", "20240301000000", "0,180"),
      example("003", "", ","),
      example("001D", "20240229235959", "0,180.100", mode="R"),
      example("000", "20240229000000", "0,-180"),
      example("004", "20240229235959", "0,179.9"),
      example("1001", "20240229235959", "0,180", id="1234567"),
      example("005", "20240229235959", "91,40"),
      example("006", "20240229235959", "0,400"),
    ].join("\r\n"),
    bom=true,
  )
}

///|
test "each split, including CRLF, BOM and a final unterminated line" {
  let bytes = directory()
  for i in 0..<=bytes.length() {
    let s = Scanner::new()
    s.push(bytes[:i].to_owned())
    s.push(bytes[i:].to_owned())
    let result = s.finish()
    assert_eq(result.scanned, 8)
    assert_eq(result.matched, 8)
    assert_eq(result.rows.map(e => e.cycle), [0, 1, 4, 1001, 5, 6, 2, 3])
    assert_true(result.rows[7].observed is None)
    assert_true(result.rows[7].lat is None)
    assert_true(result.rows[4].lon is None)
    assert_true(result.rows[5].lat is None)
    assert_true(result.rows[0].distance_km is None)
  }
}

///|
test "retain only the earliest hits, breaking ties in input order" {
  let bytes = directory()
  for k in 0..<10 {
    let s = Scanner::new(limit=k)
    for i in 0..<bytes.length() {
      s.push(bytes[i:i + 1].to_owned())
    }
    let result = s.finish()
    assert_eq(result.matched, 8)
    assert_eq(result.rows.length(), k.min(8))
    let expected = [0, 1, 4, 1001, 5, 6, 2, 3]
    for j, row in result.rows {
      assert_eq(row.cycle, expected[j])
    }
  }
}

///|
test "spatial filters intersect with float and observation time" {
  let s = Scanner::new(
    box=Some(@profiles.box("170,-5,-170,5")),
    near=Some(@profiles.near("180,0,12")),
    wmo=Some("12345"),
    start=Some("20240229235959"),
    end=Some("2024-02-29"),
  )
  s.push(directory())
  let result = s.finish()
  assert_eq(result.scanned, 8)
  assert_eq(result.matched, 2)
  assert_eq(result.rows.map(e => e.cycle), [1, 4])
  let a = result.rows[0]
  assert_eq(a.file, "demo/12345/profiles/R12345_001D.nc")
  assert_eq(a.wmo, "12345")
  assert_eq(a.mode, "R")
  assert_eq(a.direction, "D")
  assert_eq(result.rows[1].direction, "A")
  assert_eq(a.updated, "20240401120000")
  assert_eq(a.observed, Some("20240229235959"))
  assert_true(a.wrapped)
  assert_eq(a.lon, Some(-179.9))
  guard a.distance_km is Some(d) else { fail("missing distance") }
  assert_true((d - 11.119492664).abs() < 1.0e-8)
}

///|
test "closed spatial boundaries and missing metadata" {
  let globe = Scanner::new(box=Some(@profiles.box("-180,-90,180,90")))
  globe.push(directory())
  assert_eq(globe.finish().matched, 5)
  let zero = Scanner::new(near=Some(@profiles.near("180,0,0")))
  zero.push(directory())
  assert_eq(zero.finish().rows.map(e => e.cycle), [0, 1001, 2])
  let single = Scanner::new(box=Some(@profiles.box("-179.9,0,-179.9,0")))
  single.push(directory())
  assert_eq(single.finish().rows.map(e => e.cycle), [1])
  let start = Scanner::new(start=Some("2024-02-29"))
  start.push(directory())
  assert_eq(start.finish().matched, 7)
  let end = Scanner::new(end=Some("20240229000000"))
  end.push(directory())
  assert_eq(end.finish().matched, 1)
}

///|
fn rejects(action : () -> Unit raise) -> Unit raise {
  let bad = try {
    action()
    false
  } catch {
    _ => true
  }
  assert_true(bad)
}

///|
test "invalid filters and calendar values" {
  for
    value in [
      "1900-02-29", "2024-00-01", "2024-02-30", "20240101240000", "20240101000060",
      "20240101", "2024/01/01",
    ] {
    rejects(() => ignore(Scanner::new(start=Some(value))))
  }
  ignore(Scanner::new(start=Some("2000-02-29")))
  rejects(() => {
    ignore(Scanner::new(start=Some("2000-03-01"), end=Some("2000-02-28")))
  })
  for value in ["1234", "123456", "12345678", "12.45", "----1", "00000"] {
    rejects(() => ignore(Scanner::new(wmo=Some(value))))
  }
  rejects(() => ignore(Scanner::new(limit=-1)))
  rejects(() => ignore(Scanner::new(limit=100001)))
  rejects(() => {
    ignore(Scanner::new(box=Some({ west: 0, east: 1, south: 5, north: 4, })))
  })
  rejects(() => {
    ignore(Scanner::new(near=Some({ lon: 0, lat: 91, radius_km: 1, })))
  })
}

///|
test "malformed records invalidate the scan even when filtered out" {
  let valid = example("001", "20240229235959", "2,3")
  for
    bad in [
      example("100", "20230229000000", "2,3"),
      example("100", "20240229000000", "2,"),
      example("100", "20240229000000", "NaN,3"),
      example("100", "20240229000000", "2,1.2.3"),
      example("1", "", "2,3"),
      example("001", "", "2,3", mode="B"),
      "../../" + valid,
      "demo/12346/profiles/D12345_001.nc,,2,3,P,123,XX,20240401120000",
      valid + ",extra",
      valid + "x",
      "short",
      columns,
    ] {
    let scan = Scanner::new(wmo=Some("1234567"), limit=0)
    scan.push(@utf8.encode(columns + "\n" + valid + "\n"))
    rejects(() => scan.push(@utf8.encode(bad + "\n")))
    rejects(() => ignore(scan.finish()))
  }
}

///|
test "missing header, line size and one-shot semantics" {
  rejects(() => ignore(Scanner::new().finish()))
  rejects(() => Scanner::new().push(b"file,date\n"))
  let s = Scanner::new()
  s.push(Bytes::make(4096, b'#'))
  rejects(() => s.push(b"#"))
  rejects(() => ignore(s.finish()))
  let t = Scanner::new()
  t.push(@utf8.encode(columns))
  assert_eq(t.finish().scanned, 0)
  rejects(() => ignore(t.finish()))
  rejects(() => t.push(b""))
}
