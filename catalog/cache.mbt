///|
/// A local cache contains LF-terminated ASCII profile records, followed by
/// a block directory and a 16-byte trailer (magic, directory size, Adler-32).
/// Integers use network byte order. Checksums detect accidental damage only.
let cache_magic : Bytes = b"ARGOidx1"

///|
const DIRECTORY_LIMIT : Int32 = 33554432

///|
const READ_LIMIT : Int32 = 1048576

///|
const ROW_LIMIT : Int32 = 32

///|
fn checksum(bytes : BytesView) -> Int32 {
  let mut a = 1
  let mut b = 0
  let mut pos = 0
  while pos < bytes.length() {
    let end = pos + (bytes.length() - pos).min(1024)
    while pos < end {
      a += bytes[pos].to_int()
      b += a
      pos += 1
    }
    a = a % 65521
    b = b % 65521
  }
  (b << 16) | a
}

///|
fn unpack(data : Bytes, pos : Int32) -> Int32 {
  (data[pos].to_int() << 24) |
  (data[pos + 1].to_int() << 16) |
  (data[pos + 2].to_int() << 8) |
  data[pos + 3].to_int()
}

///|
/// Reserve a separate range for seven-digit identifiers with leading zeros.
fn cache_id(bytes : BytesView) -> Int32 raise {
  decimal(bytes) + (if bytes.length() == 7 { 10000000 } else { 0 })
}

///|
fn day_code(timestamp : Double) -> Int32 {
  (timestamp / 1000000.0).to_int()
}

///|
priv struct CacheWriter {
  emit : (Bytes) -> Unit
  output : @buffer.Buffer
  directory : @buffer.Buffer
  page : @buffer.Buffer
  cells : Array[Int32]
  mut body : Int32
  mut count : Int32
  mut id : Int32
  mut start : Int32
  mut end_day : Int32
  mut first_update : Int32
  mut last_update : Int32
}

///|
/// Each block contains up to 32 consecutive rows from a single float.
/// Directory entry: WMO key, byte length, checksum, four inclusive day
/// bounds, row count (u8), cell count (u8), then 5-degree cell IDs (u16).
fn CacheWriter::seal(self : CacheWriter) -> Unit raise {
  if self.count == 0 {
    return
  }
  let page = self.page.to_bytes()
  let dir = self.directory
  guard dir.length() <= DIRECTORY_LIMIT - 30 - 2 * self.cells.length() &&
    self.body <= 2147483647 - DIRECTORY_LIMIT - 16 - page.length() else {
    fail("profile cache too large")
  }
  self.body += page.length()
  dir.write_int_be(self.id)
  dir.write_int_be(page.length())
  dir.write_int_be(checksum(page))
  dir.write_int_be(self.start)
  dir.write_int_be(self.end_day)
  dir.write_int_be(self.first_update)
  dir.write_int_be(self.last_update)
  dir.write_byte(self.count.to_byte())
  dir.write_byte(self.cells.length().to_byte())
  for tile in self.cells {
    dir.write_byte((tile >> 8).to_byte())
    dir.write_byte((tile & 255).to_byte())
  }
  self.output.write_bytes(page)
  if self.output.length() >= READ_LIMIT {
    (self.emit)(self.output.to_bytes())
    self.output.reset()
  }
  self.page.reset()
  self.cells.clear()
  self.count = 0
}

///|
fn CacheWriter::append(
  self : CacheWriter,
  line : BytesView,
  id : Int32,
  day : Int32,
  revision : Int32,
  tile : Int32,
) -> Unit raise {
  if self.count == ROW_LIMIT || self.id != id {
    self.seal()
  }
  if self.count == 0 {
    self.id = id
    self.start = 0
    self.end_day = 0
    self.first_update = revision
    self.last_update = revision
  }
  if day > 0 {
    if self.start == 0 || day < self.start {
      self.start = day
    }
    self.end_day = self.end_day.max(day)
  }
  self.first_update = self.first_update.min(revision)
  self.last_update = self.last_update.max(revision)
  if !self.cells.contains(tile) {
    self.cells.push(tile)
  }
  self.count += 1
  self.page.write_bytes(line)
  self.page.write_byte(b'\n')
}

///|
/// Stream cache chunks to temporary storage. Publish only after finish succeeds.
pub struct CacheBuilder {
  priv scanner : Scanner
}

///|
pub fn CacheBuilder::new(emit : (Bytes) -> Unit) -> CacheBuilder raise {
  let scanner = Scanner::new(limit=0)
  scanner.cache = Some({
    emit,
    output: @buffer.Buffer(),
    directory: @buffer.Buffer(),
    page: @buffer.Buffer(),
    cells: [],
    body: 0,
    count: 0,
    id: 0,
    start: 0,
    end_day: 0,
    first_update: 0,
    last_update: 0,
  })
  { scanner, }
}

///|
pub fn CacheBuilder::push(self : CacheBuilder, data : Bytes) -> Unit raise {
  self.scanner.push(data)
}

///|
pub fn CacheBuilder::finish(self : CacheBuilder) -> Unit raise {
  ignore(self.scanner.finish())
  let writer = self.scanner.cache.unwrap()
  self.scanner.cache = None
  writer.seal()
  if !writer.output.is_empty() {
    (writer.emit)(writer.output.to_bytes())
  }
  let dir = writer.directory.to_bytes()
  let trailer = @buffer.Buffer()
  trailer.write_bytes(cache_magic)
  trailer.write_int_be(dir.length())
  trailer.write_int_be(checksum(dir))
  if !dir.is_empty() {
    (writer.emit)(dir)
  }
  (writer.emit)(trailer.to_bytes())
}

///|
/// Read the last 16 bytes first. The returned size excludes this trailer.
pub fn cache_directory_size(trailer : Bytes) -> Int32 raise {
  guard trailer.length() == 16 && trailer[:8] == cache_magic[:] else {
    fail("unsupported profile cache")
  }
  let size = unpack(trailer, 8)
  guard size >= 0 && size <= DIRECTORY_LIMIT else {
    fail("invalid directory size")
  }
  size
}

///|
pub struct Cache {
  priv directory : Bytes
  blocks : Int32
  total : Int32
}

///|
fn tile_at(dir : Bytes, pos : Int32) -> Int32 {
  (dir[pos].to_int() << 8) | dir[pos + 1].to_int()
}

///|
/// Retain only the directory. Verify payload checksums when reading blocks.
pub fn Cache::open(
  trailer : Bytes,
  directory : Bytes,
  body_size : Int32,
) -> Cache raise {
  guard cache_directory_size(trailer) == directory.length() &&
    body_size >= 0 &&
    body_size <= 2147483647 - DIRECTORY_LIMIT - 16 &&
    checksum(directory) == unpack(trailer, 12) else {
    fail("invalid profile directory")
  }
  let mut pos = 0
  let mut left = body_size
  let mut total = 0
  let mut blocks = 0
  while pos < directory.length() {
    guard directory.length() - pos >= 30 else { fail("truncated directory") }
    let id = unpack(directory, pos)
    let size = unpack(directory, pos + 4)
    let first = unpack(directory, pos + 12)
    let last = unpack(directory, pos + 16)
    let revised = unpack(directory, pos + 20)
    let updated = unpack(directory, pos + 24)
    let count = directory[pos + 28].to_int()
    let cells = directory[pos + 29].to_int()
    guard ((id > 0 && id <= 99999) || (id > 10000000 && id < 20000000)) &&
      count > 0 &&
      count <= ROW_LIMIT &&
      cells > 0 &&
      cells <= count &&
      size >= count &&
      size <= 4097 * count &&
      size <= left &&
      (
        (first == 0 && last == 0) ||
        (first >= 10101 && first <= last && last <= 99991231)
      ) &&
      revised >= 10101 &&
      revised <= updated &&
      updated <= 99991231 &&
      directory.length() - pos >= 30 + cells * 2 else {
      fail("invalid block metadata")
    }
    pos += 30
    for _ in 0..<cells {
      guard tile_at(directory, pos) <= UNLOCATED else {
        fail("invalid cell ID")
      }
      pos += 2
    }
    total += count
    left -= size
    blocks += 1
  }
  guard left == 0 else { fail("cache body size mismatch") }
  { directory, blocks, total, }
}

///|
/// A byte interval in the body. Adjacent selected blocks are combined.
pub struct Span {
  offset : Int32
  size : Int32
}

///|
pub struct CacheQuery {
  priv scanner : Scanner
  priv directory : Bytes
  priv selected : Array[Int32]
  priv reads : Array[Span]
  priv mut consumed : Int32
  priv mut received : Int32
  priv mut closed : Bool
}

///|
fn overlaps(
  first : Int32,
  last : Int32,
  lower : Double?,
  upper : Double?,
) -> Bool {
  if lower is Some(day) && last < day_code(day) {
    return false
  }
  if upper is Some(day) && (first == 0 || first > day_code(day)) {
    return false
  }
  true
}

///|
/// Summaries only reject impossible matches. The scanner still applies
/// the original exact UTC boundaries, spatial tests and result limit.
pub fn Cache::query(
  self : Cache,
  options : Map[String, String],
) -> CacheQuery raise {
  let scanner = from_options(options)
  scanner.has_header = true
  let id = match scanner.id {
    None => 0
    Some(s) => cache_id(s)
  }
  let spatial = scanner.area is Some(_) || scanner.bounds is Some(_)
  let allowed = FixedArray::makei(UNLOCATED + 1, i => scanner.visits(i))
  let dir = self.directory
  let selected : Array[Int32] = []
  let reads : Array[Span] = []
  let mut pos = 0
  let mut offset = 0
  let mut span = 0
  while pos < dir.length() {
    let size = unpack(dir, pos + 4)
    let stop = pos + 30 + dir[pos + 29].to_int() * 2
    let mut visit = (id == 0 || unpack(dir, pos) == id) &&
      overlaps(
        unpack(dir, pos + 12),
        unpack(dir, pos + 16),
        scanner.lower,
        scanner.upper,
      ) &&
      overlaps(
        unpack(dir, pos + 20),
        unpack(dir, pos + 24),
        scanner.changed_from,
        scanner.changed_to,
      )
    if visit && spatial {
      visit = false
      for t = pos + 30; t < stop; t = t + 2 {
        if allowed[tile_at(dir, t)] {
          visit = true
          break
        }
      }
    }
    if span > 0 && (!visit || span + size > READ_LIMIT) {
      reads.push({ offset: offset - span, size: span, })
      span = 0
    }
    if visit {
      selected.push(pos)
      span += size
    }
    offset += size
    pos = stop
  }
  if span > 0 {
    reads.push({ offset: offset - span, size: span, })
  }
  {
    scanner,
    directory: dir,
    selected,
    reads,
    consumed: 0,
    received: 0,
    closed: false,
  }
}

///|
pub fn CacheQuery::spans(self : CacheQuery) -> Array[Span] {
  self.reads.copy()
}

///|
/// Supply one complete span per call, in file order. Any error is fatal.
pub fn CacheQuery::push(self : CacheQuery, bytes : Bytes) -> Unit raise {
  guard !self.closed else { fail("cache query closed") }
  self.closed = true
  guard self.received < self.reads.length() &&
    bytes.length() == self.reads[self.received].size else {
    fail("wrong span size")
  }
  let dir = self.directory
  let mut start = 0
  while start < bytes.length() {
    let pos = self.selected[self.consumed]
    let stop = start + unpack(dir, pos + 4)
    guard bytes[stop - 1] == b'\n' &&
      checksum(bytes[start:stop]) == unpack(dir, pos + 8) else {
      fail("invalid cache block")
    }
    let before = self.scanner.scanned
    for i in start..<stop {
      if bytes[i] == b'\n' {
        guard i > start && i - start <= 4096 else { fail("bad cache row size") }
        self.scanner.row(bytes[start:i])
        start = i + 1
      }
    }
    guard self.scanner.scanned - before == dir[pos + 28].to_int() else {
      fail("cache row count mismatch")
    }
    self.consumed += 1
  }
  self.received += 1
  self.closed = false
}

///|
pub fn CacheQuery::finish(self : CacheQuery) -> ResultSet raise {
  guard !self.closed else { fail("cache query closed") }
  self.closed = true
  guard self.consumed == self.selected.length() else {
    fail("missing cache blocks")
  }
  self.scanner.finish()
}
