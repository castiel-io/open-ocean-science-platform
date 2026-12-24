///|
fn reject(action : () -> Unit raise) -> Unit raise {
  let failed = try {
    action()
    false
  } catch {
    _ => true
  }
  assert_true(failed)
}

///|
fn header() -> String {
  "year, mo,source_dataset, region, extent,   area\r\n"
}

///|
test "source transitions and independent extent and area gaps" {
  let rows = parse(
    header() +
    "1986,9,NSIDC-0051,N,8,5\n1987,9,NSIDC-0051,N,7.5,-9999\n" +
    "1988,9,-9999,N,-9999,-9999\n2024, 9,\"NSIDC-0051,NSIDC-0081\", N, 5, 3",
  )
  assert_eq(rows[1].extent, Some(7.5))
  assert_eq(rows[1].area, None)
  assert_eq(rows[2].extent, None)
  assert_eq(rows[3].year, 2024)
  let a = analyze([rows], first=1986, last=1987, detail=true)
  assert_true(
    a[2]
    is {
      "area_anomaly_pct": Null,
      "extent_anomaly_mkm2": Number(-0.25, ..),
      ..
    },
  )
  assert_true(a[3] is { "reported": True, "extent_mkm2": Null, .. })
  assert_true(a[4] is { "reported": False, "area_mkm2": Null, .. })
  assert_eq(a.length(), 40)
}

///|
test "80 percent support is inclusive and each metric sets its own baseline" {
  let t : Array[Month] = Array::makei(5, i => {
    year: 1990 + i,
    month: 2,
    region: "S",
    extent: if i == 4 {
      None
    } else {
      Some(5)
    },
    area: if i >= 3 {
      None
    } else {
      Some(4)
    },
  })
  let result = analyze([t], first=1990, last=1994, detail=true)
  assert_true(
    result[1]
    is {
      "extent_anomaly_pct": Number(0, ..),
      "area_anomaly_pct": Null,
      "area_mkm2": Number(4, ..),
      ..
    },
  )
  assert_true(
    result[0]
    is {
      "periods": [
        {
          "extent": {
            "minimum_year": Number(1990, ..),
            "baseline_years": Number(4, ..),
            ..
          },
          "area": {
            "baseline_mkm2": Null,
            "trend_mkm2_per_decade": Number(0, ..),
            ..
          },
          ..
        },
      ],
      ..
    },
  )
}

///|
test "reverse pole order, irregular years and nonzero normalized slope" {
  let table = parse(
    header() +
    "2001,1,NSIDC-0051,S,4,2\n2003,1,NSIDC-0051,S,5,3\n2007,1,NSIDC-0051,S,7,3",
  )
  let north = parse(header() + "2001,1,NSIDC-0051,N,8,6")
  let result = analyze([table, north], first=2001, last=2001)
  assert_eq(result, analyze([north, table], first=2001, last=2001))
  guard result[0]
    is {
      "periods": [
        {
          "region": String("N"),
          "extent": { "trend_mkm2_per_decade": Null, .. },
          ..
        },
        {
          "region": String("S"),
          "extent": {
            "trend_pct_per_decade": Number(v, ..),
            "missing_years": Number(4, ..),
            ..
          },
          ..
        },
      ],
      ..
    } else {
    fail("Unexpected trend.")
  }
  assert_true((v - 125).abs() < 1.0e-9)
}

///|
test "zero base and fully missing series never divide by zero" {
  let table = parse(
    header() +
    "2000,2,NSIDC-0051,S,0,\n2001,2,NSIDC-0051,S,1,\n2002,2,NSIDC-0051,S,2,",
  )
  let r = analyze([table], first=2000, last=2000, detail=true)
  assert_true(
    r[3]
    is {
      "area_mkm2": Null,
      "extent_anomaly_mkm2": Number(2, ..),
      "extent_anomaly_pct": Null,
      ..
    },
  )
  assert_true(
    r[0]
    is {
      "periods": [
        {
          "area": { "minimum_year": Null, "maximum_mkm2": Null, .. },
          "extent": { "trend_pct_per_decade": Null, .. },
          ..
        },
      ],
      ..
    },
  )
}

///|
test "reject duplicate, mixed, impossible and malformed records" {
  let s = "2000,9,NSIDC-0051,N,4,2"
  let table = parse(header() + s)
  for
    bad in [
      "",
      s + "\n" + s,
      s + "\n2001,9,NSIDC-0051,S,4,2",
      s + "\n2001,8,NSIDC-0051,N,5,3",
      "2000,13,NSIDC-0051,N,4,3",
      "2000,9,NSIDC-0051,N,3,4",
      "2000,9,NSIDC-0051,N,-1,2",
      "2000,9,NSIDC-0051,N,5,NaN",
      "2000,9,\"NSIDC-0051,NSIDC-0081,N,4,2",
      "2000,9,-9999,N,4,2",
    ] {
    reject(() => ignore(parse(header() + bad)))
  }
  reject(() => ignore(analyze([table, table])))
  reject(() => ignore(analyze([table], first=2001, last=2000)))
  reject(() => ignore(analyze([])))
}
