///|
fn same_rows(
  grid : Grid,
  data : Bytes,
  options : Map[String, String],
) -> Unit raise {
  let stream = from_options(options)
  stream.push(data)
  let a = stream.finish()
  let b = grid.query(options)
  assert_true(a.scanned >= b.scanned)
  assert_eq(a.matched, b.matched)
  assert_eq(
    a.rows.map(x => entry(x).stringify()),
    b.rows.map(x => entry(x).stringify()),
  )
}

///|
test "grid keeps wrapped and unlocated records distinct and preserves all filters" {
  let b = GridBuilder::new()
  let data = directory()
  for i = 0; i < data.length(); i = i + 11 {
    b.push(data[i:(i + 11).min(data.length())].to_owned())
  }
  let g = b.finish()
  assert_eq((g.total, g.unlocated), (8, 3))
  let bins = g.counts()
  assert_eq(bins.length(), 2592)
  assert_eq(bins[18 * 72], 4)
  assert_eq(bins[18 * 72 + 71], 1)
  bins[18 * 72] = 0
  assert_eq(g.counts()[18 * 72], 4)
  for
    options in [
      {},
      { "near": "180,0,0" },
      { "box": "180,0,180,0" },
      { "box": "175,0,180,0" },
      { "box": "-180,0,-180,0" },
      { "box": "170,-90,-170,90", "near": "0,90,11000", "limit": "2" },
      { "changed-from": "2024-04-01", "direction": "D", "cycle": "1" },
      { "limit": "0", "wmo": "12345" },
      { "start": "2024-03-01" },
    ] {
    same_rows(g, data, options)
  }
  assert_eq(g.query({ "box": "0,0,10,10" }).scanned, 0)
  assert_true((Some(g.query({ "bad": "" })) catch { _ => None }) is None)
  assert_true((Some(b.finish()) catch { _ => None }) is None)
  assert_true((Some(b.push(data)) catch { _ => None }) is None)
}

///|
test "cross-page timestamps use original input order even at the result cutoff" {
  let rows = [columns]
  for i in 0..<1100 {
    let coords = if i == 0 { "90,32" } else { "90,-121" }
    rows.push(example("001", "20200101000000", coords))
  }
  rows.push(example("002", "", "-90,90"))
  rows.push(example("003", "", "-90,-90"))
  let data = @utf8.encode(rows.join("\n"))
  let b = GridBuilder::new()
  b.push(data)
  let grid = b.finish()
  same_rows(grid, data, { "near": "0,90,0", "limit": "1" })
  same_rows(grid, data, { "near": "90,-90,0", "limit": "1" })
  same_rows(grid, data, { "box": "-180,-90,180,90", "limit": "1102" })
  assert_eq(
    grid.query({ "near": "0,90,0", "limit": "1" }).rows[0].lon,
    Some(32.0),
  )
}

///|
test "builder never publishes a truncated or malformed directory" {
  let b = GridBuilder::new()
  b.push(directory())
  b.push(b"\nbad")
  assert_true((Some(b.finish()) catch { _ => None }) is None)
  assert_true((Some(b.finish()) catch { _ => None }) is None)
  let empty = GridBuilder::new()
  empty.push(@utf8.encode(columns))
  assert_eq(empty.finish().total, 0)
}

///|
test "exact tile edges visit only their owning cell, including the north pole" {
  let rows = [columns]
  for
    xy in [
      "0,-0.000001", "-0.000001,0", "0,0", "90,180", "90,179.999999", "90,-180",
      "89.999999,-175",
    ] {
    rows.push(example("001", "20240101000000", xy))
  }
  let data = @utf8.encode(rows.join("\n"))
  let b = GridBuilder::new()
  b.push(data)
  let grid = b.finish()
  for
    (extent, candidates) in [
      ("0,0,0,0", 1),
      ("180,90,180,90", 2),
      ("-180,90,-180,90", 2),
      ("175,90,-180,90", 3),
    ] {
    let options = { "box": extent }
    same_rows(grid, data, options)
    assert_eq(grid.query(options).scanned, candidates)
  }
  for
    area in [
      "0,0,0", "-180,90,0", "-175,89.999999,0", "-0.000001,0,0", "0,-0.000001,0",
    ] {
    same_rows(grid, data, { "near": area })
  }
}
