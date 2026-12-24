///|
/// Replace a half-open byte interval of the old cache. Offsets always refer
/// to the unmodified file. Apply the edits in order, copying intervening
/// ranges verbatim. The last edit replaces the directory and trailer.
pub struct Splice {
  offset : Int32
  size : Int32
  data : Bytes
}

///|
pub struct Changes {
  edits : Array[Splice]
  scanned : Int32
  inserted : Int32
  replaced : Int32
  removed : Int32
  unchanged : Int32
}

///|
priv struct Action {
  row : Bytes?
  mut seen : Bool
}

///|
priv struct Block {
  offset : Int32
  pos : Int32
}

///|
/// A change set is atomic. Only finish() can expose replacement bytes.
pub struct Update {
  priv actions : Map[String, Action]
  priv order : Array[Action]
  priv source : Bytes
  priv body : Int32
  priv blocks : Array[Block]
  priv reads : Array[Span]
  priv rebuilt : CacheBuilder
  priv tail : @buffer.Buffer
  priv check : Scanner
  priv edits : Array[Splice]
  priv mut received : Int32
  priv mut consumed : Int32
  priv mut dir_pos : Int32
  priv mut replaced : Int32
  priv mut removed : Int32
  priv mut unchanged : Int32
  priv mut closed : Bool
}

///|
/// Key by exact relative GDAC path. A missing row in the delta never
/// deletes an observation. To rename a file, remove and insert explicitly.
pub fn Cache::update(
  self : Cache,
  upsert : Array[String],
  remove : Array[String],
) -> Update raise {
  guard upsert.length() <= 4096 &&
    remove.length() <= 4096 &&
    upsert.length() + remove.length() >= 1 &&
    upsert.length() + remove.length() <= 4096 else {
    fail("Expected 1..4096 changes.")
  }
  let actions : Map[String, Action] = Map([])
  let order = []
  let floats : Map[Int32, Bool] = Map([])
  let check = Scanner::new(limit=0)
  check.has_header = true
  let mut remaining = 4194304
  for (items, deleting) in [(upsert, false), (remove, true)] {
    for text in items {
      guard !text.is_empty() &&
        text.length() <= 4096 &&
        text.length() <= remaining else {
        fail("Invalid change size.")
      }
      remaining -= text.length()
      let bytes = @utf8.encode(text)
      guard bytes.length() == text.length() &&
        bytes[bytes.length() - 1] != b'\r' else {
        fail("Expected one ASCII record or path.")
      }
      let path = if deleting {
        bytes[:]
      } else {
        check.row(bytes)
        bytes[:check.commas[0]]
      }
      let key = file_key(path)
      let name = @utf8.decode(path)
      guard !actions.contains(name) else { fail("Duplicate change.") }
      let edit : Action = {
        row: if deleting {
          None
        } else {
          Some(bytes)
        },
        seen: false,
      }
      actions[name] = edit
      order.push(edit)
      floats[cache_id(key.wmo)] = true
    }
  }
  check.scanned = 0
  let dir = self.directory
  let blocks : Array[Block] = []
  let reads : Array[Span] = []
  let mut pos = 0
  let mut offset = 0
  let mut span = 0
  while pos < dir.length() {
    let used = floats.contains(unpack(dir, pos))
    let size = unpack(dir, pos + 4)
    if span > 0 && (!used || span + size > READ_LIMIT) {
      reads.push({ offset: offset - span, size: span, })
      span = 0
    }
    if used {
      blocks.push({ offset, pos, })
      span += size
    }
    offset += size
    pos += 30 + dir[pos + 29].to_int() * 2
  }
  if span > 0 {
    reads.push({ offset: offset - span, size: span, })
  }
  let tail = @buffer.Buffer()
  let rebuilt = CacheBuilder::new(chunk => tail.write_bytes(chunk))
  rebuilt.scanner.has_header = true
  {
    actions,
    order,
    source: dir,
    body: offset,
    blocks,
    reads,
    rebuilt,
    tail,
    check,
    edits: [],
    received: 0,
    consumed: 0,
    dir_pos: 0,
    replaced: 0,
    removed: 0,
    unchanged: 0,
    closed: false,
  }
}

///|
/// Only payload blocks belonging to changed floats are needed.
pub fn Update::spans(self : Update) -> Array[Span] {
  self.reads.copy()
}

///|
fn Update::block(self : Update, block : Block, page : BytesView) -> Unit raise {
  let dir = self.source
  let pos = block.pos
  guard checksum(page) == unpack(dir, pos + 8) &&
    page[page.length() - 1] == b'\n' else {
    fail("Invalid cache block.")
  }
  let rows : Array[BytesView] = []
  let before = self.check.scanned
  let mut changed = false
  let mut start = 0
  for i in 0..<page.length() {
    if page[i] != b'\n' {
      continue
    }
    guard i > start && i - start <= 4096 && page[i - 1] != b'\r' else {
      fail("Invalid cache row.")
    }
    let line = page[start:i]
    start = i + 1
    self.check.row(line)
    let path = line[:self.check.commas[0]]
    guard cache_id(file_key(path).wmo) == unpack(dir, pos) else {
      fail("Wrong float in cache block.")
    }
    guard self.actions.get(@utf8.decode(path)) is Some(action) else {
      rows.push(line)
      continue
    }
    guard !action.seen else { fail("Ambiguous path in source cache.") }
    action.seen = true
    match action.row {
      None => {
        changed = true
        self.removed += 1
      }
      Some(new) => {
        if new[:] == line {
          self.unchanged += 1
        } else {
          // Both rows have already passed timestamp validation.
          guard timestamp(new[new.length() - 14:]) >
            timestamp(line[line.length() - 14:]) else {
            fail("Expected a newer update time.")
          }
          changed = true
          self.replaced += 1
        }
        rows.push(new[:])
      }
    }
  }
  guard self.check.scanned - before == dir[pos + 28].to_int() else {
    fail("Wrong block count.")
  }
  if !changed {
    return
  }
  let writer = self.rebuilt.scanner.cache.unwrap()
  writer.directory.write_bytes(dir[self.dir_pos:pos])
  self.dir_pos = pos + 30 + dir[pos + 29].to_int() * 2
  // A replacement never increases the number of rows in this block.
  // The builder therefore cannot flush a full output chunk mid-block.
  for row in rows {
    self.rebuilt.scanner.row(row)
  }
  writer.seal()
  guard writer.body <= 33554432 else {
    fail("Split this update into smaller batches.")
  }
  self.edits.push({
    offset: block.offset,
    size: page.length(),
    data: writer.output.to_bytes(),
  })
  writer.output.reset()
}

///|
/// Feed one requested span at a time, in order. Errors close the update.
pub fn Update::push(self : Update, data : Bytes) -> Unit raise {
  guard !self.closed else { fail("Update closed.") }
  self.closed = true
  guard self.received < self.reads.length() &&
    data.length() == self.reads[self.received].size else {
    fail("Wrong update span.")
  }
  let mut start = 0
  while start < data.length() {
    let block = self.blocks[self.consumed]
    let stop = start + unpack(self.source, block.pos + 4)
    self.block(block, data[start:stop])
    self.consumed += 1
    start = stop
  }
  self.received += 1
  self.closed = false
}

///|
/// Existing positions are stable. Insert new paths at the end in request
/// order to preserve file-order ties across arbitrary sequences of updates.
pub fn Update::finish(self : Update) -> Changes raise {
  guard !self.closed else { fail("Update closed.") }
  self.closed = true
  guard self.consumed == self.blocks.length() else {
    fail("Missing update blocks.")
  }
  let writer = self.rebuilt.scanner.cache.unwrap()
  writer.directory.write_bytes(self.source[self.dir_pos:])
  let mut inserted = 0
  for action in self.order {
    if !action.seen {
      guard action.row is Some(line) else { fail("Unmatched removal.") }
      self.rebuilt.scanner.row(line)
      inserted += 1
    }
  }
  self.rebuilt.finish()
  let mut removed_bytes = 0
  for piece in self.edits {
    removed_bytes += piece.size
  }
  guard self.body - removed_bytes <=
    2147483647 - DIRECTORY_LIMIT - 16 - writer.body &&
    writer.directory.length() <= DIRECTORY_LIMIT else {
    fail("Updated cache too large.")
  }
  self.edits.push({
    offset: self.body,
    size: self.source.length() + 16,
    data: self.tail.to_bytes(),
  })
  {
    edits: self.edits,
    scanned: self.check.scanned,
    inserted,
    replaced: self.replaced,
    removed: self.removed,
    unchanged: self.unchanged,
  }
}
