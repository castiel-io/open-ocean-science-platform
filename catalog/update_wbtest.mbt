///|
fn revise(
  data : Bytes,
  upsert : Array[String],
  remove : Array[String],
) -> (Bytes, Changes) raise {
  let update = reopen(data).update(upsert, remove)
  for span in update.spans() {
    update.push(data[span.offset:span.offset + span.size].to_owned())
  }
  let changes = update.finish()
  let out = @buffer.Buffer()
  let mut cursor = 0
  for piece in changes.edits {
    out.write_bytesview(data[cursor:piece.offset])
    out.write_bytesview(piece.data)
    cursor = piece.offset + piece.size
  }
  assert_eq(cursor, data.length())
  assert_true((Some(update.finish()) catch { _ => None }) is None)
  (out.to_bytes(), changes)
}

///|
test "replace and remove in place, append new paths and match a fresh index" {
  let date = "20240301000000"
  let old = example("000", date, "0,10")
  let other = example("003", date, "1,2", id="0012345")
  let gone = example("001", date, "3,4")
  let keep = example("002", date, "1,2")
  let changed = "demo/12345/profiles/D12345_000.nc,20240301000000,0,181,P,123,XX,20240501120000"
  let added = example("004", date, "0,179")
  let new_float = example("001", "", "5,6", id="7654321")
  let base = cache_file(
    @utf8.encode([columns, old, other, gone, keep].join("\n")),
  )
  let (data, stats) = revise(base, [added, keep, changed, new_float], [
    "demo/12345/profiles/D12345_001.nc",
  ])
  assert_eq(
    (
      stats.scanned,
      stats.inserted,
      stats.replaced,
      stats.removed,
      stats.unchanged,
    ),
    (3, 2, 1, 1, 1),
  )
  assert_eq(stats.edits.length(), 3)
  let fresh = cache_file(
    @utf8.encode([columns, changed, other, keep, added, new_float].join("\n")),
  )
  let cache = reopen(data)
  assert_eq(cache.total, 5)
  for
    options in [
      {},
      { "wmo": "12345", "limit": "2" },
      { "box": "179,-5,-179,5" },
      { "changed-from": "2024-05-01" },
      { "wmo": "0012345" },
      { "end": "2024-03-01" },
      { "cycle": "1" },
    ] {
    let a = cached(data, cache.query(options))
    let b = cached(fresh, reopen(fresh).query(options))
    assert_eq(a.matched, b.matched)
    assert_eq(
      a.rows.map(x => entry(x).stringify()),
      b.rows.map(x => entry(x).stringify()),
    )
  }
  assert_eq(cached(base, reopen(base).query({})).matched, 4)
  let (same, info) = revise(data, [changed, added], [])
  assert_eq(same, data)
  assert_eq((info.edits.length(), info.unchanged), (1, 2))
}

///|
test "delete a complete block, preserve disjoint blocks and repopulate an empty index" {
  let rows = [columns]
  let paths = []
  for i in 100..<165 {
    rows.push(example(i.to_string(), "20240101000000", "0,0"))
    paths.push("demo/12345/profiles/D12345_\{i}.nc")
  }
  let base = cache_file(@utf8.encode(rows.join("\n")))
  let (small, stats) = revise(base, [], paths[32:64].to_owned())
  assert_eq((stats.scanned, stats.removed, stats.edits.length()), (65, 32, 2))
  assert_eq(reopen(small).blocks, 2)
  assert_eq(cached(small, reopen(small).query({})).rows[32].cycle, 164)
  let (empty, _) = revise(base, [], paths)
  assert_eq((reopen(empty).total, empty.length()), (0, 16))
  let (again, info) = revise(empty, rows[1:].to_owned(), [])
  assert_eq((info.scanned, info.inserted), (0, 65))
  assert_eq(again, base)
}

///|
test "reject conflicting, unknown, malformed, stale or ambiguous edits" {
  let old = example("001", "20240101000000", "10,10")
  let path = "demo/12345/profiles/D12345_001.nc"
  let base = cache_file(@utf8.encode(columns + "\n" + old))
  let repeated = cache_file(@utf8.encode(columns + "\n" + old + "\n" + old))
  let stale = old[:old.length() - 14].to_owned() + "20230101000000"
  for
    (upsert, remove) in [
      ([], []),
      ([old, old], []),
      ([old], [path]),
      ([], [path, path]),
      ([old + "\r"], []),
      ([old + "\n"], []),
      ([columns], []),
      ([stale], []),
      ([example("001", "20240101000000", "10,11")], []),
      ([example("003", "20240230000000", "1,1")], []),
      ([], ["demo/12345/profiles/D12345_111.nc"]),
      ([], ["../" + path]),
      ([old], ["demo/12345/profiles/D12345_777.nc"]),
      (Array::make(4097, old), []),
    ] {
    assert_true(
      (Some(revise(base, upsert, remove)) catch { _ => None }) is None,
    )
  }
  assert_true((Some(revise(repeated, [], [path])) catch { _ => None }) is None)
}

///|
test "an incomplete or corrupt update cannot produce a partial result" {
  let data = cache_file(directory())
  let cache = reopen(data)
  let remove = ["demo/12345/profiles/D12345_002.nc"]
  let missing = cache.update([], remove)
  let spans = missing.spans()
  assert_eq(spans.length(), 2)
  let bytes = data[:spans[0].size].to_owned()
  missing.push(bytes)
  assert_true((Some(missing.finish()) catch { _ => None }) is None)
  assert_true((Some(missing.push(bytes)) catch { _ => None }) is None)
  let invalid = cache.update([], remove)
  let corrupt = @buffer.Buffer()
  corrupt.write_byte(b'R')
  corrupt.write_bytesview(bytes[1:])
  assert_true(
    (Some(invalid.push(corrupt.to_bytes())) catch { _ => None }) is None,
  )
  assert_true((Some(invalid.push(bytes)) catch { _ => None }) is None)
  assert_true((Some(invalid.finish()) catch { _ => None }) is None)
  let bad = cache.update([], remove)
  assert_true((Some(bad.push(b"")) catch { _ => None }) is None)
}
