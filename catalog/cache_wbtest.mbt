///|
fn cache_file(source : Bytes) -> Bytes raise {
  let buf = @buffer.Buffer()
  let builder = CacheBuilder::new(b => buf.write_bytesview(b))
  for i = 0; i < source.length(); i = i + 23 {
    builder.push(source[i:(i + 23).min(source.length())].to_owned())
  }
  builder.finish()
  assert_true((Some(builder.finish()) catch { _ => None }) is None)
  buf.to_bytes()
}

///|
fn reopen(data : Bytes) -> Cache raise {
  let at = data.length() - 16
  let trailer = data[at:].to_owned()
  let off = at - cache_directory_size(trailer)
  Cache::open(trailer, data[off:at].to_owned(), off)
}

///|
fn cached(data : Bytes, q : CacheQuery) -> ResultSet raise {
  for span in q.spans() {
    q.push(data[span.offset:span.offset + span.size].to_owned())
  }
  q.finish()
}

///|
test "cache and scan return identical entries, including undated rows and tied cutoffs" {
  let source = directory()
  let data = cache_file(source)
  let cache = reopen(data)
  assert_eq((cache.total, cache.blocks), (8, 3))
  for
    options in [
      {},
      { "near": "180,0,0" },
      { "box": "175,0,-175,0" },
      { "start": "20240229235959", "end": "20240229235959", "limit": "1" },
      { "end": "2024-02-29" },
      { "changed-from": "20240401120000", "cycle": "1" },
      { "direction": "D", "wmo": "12345" },
      { "limit": "0" },
    ] {
    let s = from_options(options)
    s.push(source)
    let a = s.finish()
    let b = cached(data, cache.query(options))
    assert_eq(a.matched, b.matched)
    assert_eq(
      a.rows.map(x => entry(x).stringify()),
      b.rows.map(x => entry(x).stringify()),
    )
  }
  for
    options in [
      { "wmo": "55555" },
      { "start": "2024-03-02" },
      { "end": "2023-01-01" },
      { "changed-from": "2024-04-02" },
      { "changed-to": "2024-03-31" },
      { "box": "0,-5,5,5" },
    ] {
    let q = cache.query(options)
    assert_eq(q.spans().length(), 0)
    assert_eq(q.finish().scanned, 0)
  }
}

///|
test "cache skips date blocks, distinguishes leading zeros and preserves disjoint ties" {
  let rows = [columns]
  for _ in 0..<32 {
    rows.push(example("000", "20230101000000", "0,0"))
  }
  rows.push(example("005", "20240201000000", "0,180"))
  rows.push(example("006", "", "0,1", id="0012345"))
  rows.push(example("007", "20240201000000", "91,20"))
  let data = cache_file(@utf8.encode(rows.join("\n")))
  let cache = reopen(data)
  assert_eq(cache.blocks, 4)
  let q = cache.query({ "start": "2024-02-01", "limit": "1" })
  assert_eq(q.spans().length(), 2)
  let out = cached(data, q)
  assert_eq((out.scanned, out.matched, out.rows[0].cycle), (2, 2, 5))
  let undated = cached(data, cache.query({ "wmo": "0012345" }))
  assert_eq((undated.scanned, undated.rows[0].cycle), (1, 6))
  assert_eq(cached(data, cache.query({ "end": "2024-02-01" })).scanned, 34)
  assert_eq(cached(data, cache.query({ "wmo": "12345" })).matched, 34)
  assert_eq(cached(data, cache.query({ "near": "180,0,0" })).scanned, 1)
}

///|
test "reject malformed sources, bad metadata, wrong read order and incomplete results" {
  let b = CacheBuilder::new(_ => ())
  b.push(b"bogus")
  assert_true((Some(b.finish()) catch { _ => None }) is None)
  let data = cache_file(directory())
  let trailer = data[data.length() - 16:].to_owned()
  let pos = data.length() - 16 - cache_directory_size(trailer)
  let dir = data[pos:data.length() - 16].to_owned()
  assert_true(
    (Some(cache_directory_size(b"wrong")) catch { _ => None }) is None,
  )
  assert_true(
    (Some(Cache::open(trailer, dir, pos + 1)) catch { _ => None }) is None,
  )
  assert_true(
    (Some(Cache::open(trailer, b"", pos)) catch { _ => None }) is None,
  )
  let cache = reopen(data)
  let short = cache.query({})
  assert_true((Some(short.finish()) catch { _ => None }) is None)
  let q = cache.query({ "wmo": "12345" })
  let spans = q.spans()
  assert_eq(spans.length(), 2)
  let wrong = spans[1]
  assert_true(
    (Some(q.push(data[wrong.offset:wrong.offset + wrong.size].to_owned())) catch {
      _ => None
    })
    is None,
  )
  assert_true((Some(q.finish()) catch { _ => None }) is None)
  let empty = reopen(cache_file(@utf8.encode(columns)))
  assert_eq((empty.total, empty.blocks), (0, 0))
  assert_eq(empty.query({}).finish().matched, 0)
}

///|
test "cache checksums include the complete block and directory" {
  assert_eq(checksum(b"Wikipedia"), 0x11e60398)
  let data = cache_file(directory())
  let cache = reopen(data)
  let q = cache.query({})
  let size = q.spans()[0].size
  let invalid = @buffer.Buffer()
  invalid.write_byte(b'x')
  invalid.write_bytesview(data[1:size])
  assert_true((Some(q.push(invalid.to_bytes())) catch { _ => None }) is None)
  assert_true((Some(q.finish()) catch { _ => None }) is None)
  assert_eq(cached(data, cache.query({})).matched, 8)
}
