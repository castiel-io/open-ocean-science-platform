///|
test "observation date, update date, direction and cycle are independent" {
  let s = from_options({
    "start": "2024-02-29",
    "end": "2024-02-29",
    "changed-from": "20240401120000",
    "changed-to": "2024-04-01",
    "direction": "D",
    "cycle": "1",
    "wmo": "12345",
  })
  s.push(directory())
  let result = s.finish()
  assert_eq(result.matched, 1)
  assert_eq(result.rows[0].direction, "D")
  let changed = from_options({ "changed-to": "20240401115959" })
  changed.push(directory())
  assert_eq(changed.finish().matched, 0)
  let reverse = from_options({ "changed-from": "20240401120001" })
  reverse.push(directory())
  assert_eq(reverse.finish().matched, 0)
}

///|
test "counts survive a zero result limit and missing coordinates remain null" {
  let s = from_options({ "limit": "0" })
  s.push(directory())
  let lines = []
  s.finish().report(line => lines.push(line))
  assert_eq(lines.length(), 1)
  assert_true(lines[0].contains("\"matched\":8"))
  let full = from_options({})
  full.push(directory())
  let result = full.finish()
  assert_true(
    entry(result.rows[7]) is { "lat": Null, "lon": Null, "observed": Null, .. },
  )
  assert_true(
    entry(result.rows[0]) is { "lat": Number(0, ..), "distance_km": Null, .. },
  )
}

///|
test "unknown and invalid filters never expand a query" {
  for
    bad in [
      { "wom": "12345" },
      { "order": "distance" },
      { "near": "0,0,10", "order": "nearest" },
      { "near": "0,0,10", "order": "distance", "track": "1", "wmo": "12345" },
      { "order": "time", "track": "1", "wmo": "12345" },
      { "cycle": "100000" },
      { "cycle": "-1" },
      { "limit": "" },
      { "direction": "R" },
      { "changed-from": "2024-04-02", "changed-to": "2024-04-01" },
    ] {
    rejects(() => ignore(from_options(bad)))
  }
}

///|
test "nearest first across tiles and blocks, including tied cutoffs and null dates" {
  let source = @utf8.encode(
    [
      columns,
      example("007", "20230101000000", "0,179.8"),
      example("006", "", "0,-179.989"),
      example("005", "20240201000000", "0,179.989"),
      example("004", "20240301000000", "0,-179.989"),
      example("003", "20240301000000", "0,179.989"),
      example("002D", "20240401000000", "0,180"),
      example("001", "", "0,-180"),
      example("000", "20240501000000", ","),
    ].join("\n"),
  )
  let b = GridBuilder::new()
  b.push(source)
  let grid = b.finish()
  let data = cache_file(source)
  let cache = reopen(data)
  let expected = [2, 1, 3, 4, 5, 6, 7]
  for near in ["180,0,30", "-180,0,30"] {
    for k in 0..<=8 {
      let options = {
        "near": near,
        "order": "distance",
        "limit": k.to_string(),
      }
      let scan = from_options(options)
      scan.push(source)
      for
        result in [
          scan.finish(),
          grid.query(options),
          cached(data, cache.query(options)),
        ] {
        assert_eq(result.matched, 7)
        assert_eq(result.rows.length(), k.min(7))
        for i, row in result.rows {
          assert_eq(row.cycle, expected[i])
        }
        let lines = []
        result.report(line => lines.push(line))
        let flag = k < 7
        assert_true(lines[0].contains("\"truncated\":\{flag}"))
      }
    }
    let filtered = grid.query({
      "near": near,
      "order": "distance",
      "start": "2024-02-01",
      "direction": "A",
      "limit": "1",
    })
    assert_eq((filtered.matched, filtered.rows[0].cycle), (3, 3))
    let oldest = grid.query({ "near": near, "order": "time", "limit": "1" })
    assert_eq(oldest.rows[0].cycle, 7)
  }
}
