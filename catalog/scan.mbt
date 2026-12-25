///|
/// A locator from a GDAC directory. Check the actual profile file for
/// time and position QC and DATA_MODE. mode is the D or R filename prefix.
pub struct Entry {
  file : String
  wmo : String
  cycle : Int32
  mode : String
  direction : String
  observed : String?
  updated : String
  lat : Double?
  lon : Double?
  wrapped : Bool
  distance_km : Double?
}

///|
pub struct ResultSet {
  scanned : Int32
  matched : Int32
  rows : Array[Entry]
  track : Bool
  nearest : Bool
}

///|
/// The heap root is the worst retained hit. A time query leaves km and
/// path constant, so ties retain input order even when scanning tiles.
priv struct Rank {
  km : Double
  stamp : Double
  path : String
  sequence : Int32
} derive(Eq, Compare)

///|
priv struct Candidate {
  rank : Rank
  item : Entry
}

///|
impl Eq for Candidate with fn equal(a, b) {
  a.rank == b.rank
}

///|
impl Compare for Candidate with fn compare(a, b) {
  Compare::compare(a.rank, b.rank)
}

///|
/// One pass over an uncompressed GDAC core profile index. Only the best
/// limit hits and one partial line survive between calls. The input needs
/// the eight-column header. Ocean, profiler type and institution are skipped.
pub struct Scanner {
  priv bounds : @profiles.Box?
  priv area : @profiles.Near?
  priv visits_area : ((Int32) -> Bool)?
  priv id : Bytes?
  priv cycle : Int32?
  priv descending : Bool?
  priv changed_from : Double?
  priv changed_to : Double?
  priv lower : Double?
  priv upper : Double?
  priv limit : Int32
  priv nearest : Bool
  priv queue : @priority_queue.PriorityQueue[Candidate]
  priv pending : @buffer.Buffer
  priv commas : FixedArray[Int32]
  priv mut track : Bool
  priv mut tiles : FixedArray[Tile]?
  priv mut cache : CacheWriter?
  priv mut has_header : Bool
  priv mut scanned : Int32
  priv mut matched : Int32
  priv mut closed : Bool
}

///|
/// All filters intersect. Dates are inclusive UTC observation dates
/// (YYYY-MM-DD or YYYYMMDDhhmmss). A zero limit just counts matches.
/// Order by time (earliest first), or by distance to a required near point.
pub fn Scanner::new(
  box~ : @profiles.Box? = None,
  near~ : @profiles.Near? = None,
  wmo~ : String? = None,
  cycle~ : Int32? = None,
  direction~ : String? = None,
  changed_from~ : String? = None,
  changed_to~ : String? = None,
  start~ : String? = None,
  end~ : String? = None,
  limit~ : Int32 = 100,
  order~ : String = "time",
) -> Scanner raise {
  guard limit >= 0 && limit <= 100000 else { fail("limit outside 0..100000") }
  let nearest = match order {
    "time" => false
    "distance" if near is Some(_) => true
    _ => fail("expected time order or distance order with near")
  }
  if box is Some(b) && !b.contains(b.west, b.south) {
    fail("invalid box")
  }
  if near is Some(n) && !n.contains(n.lon, n.lat) {
    fail("invalid circle")
  }
  let id = match wmo {
    None => None
    Some(text) => {
      guard text.length() <= 7 else { fail("invalid WMO number") }
      let bytes = @utf8.encode(text)
      identifier(bytes)
      Some(bytes)
    }
  }
  if cycle is Some(n) && (n < 0 || n > 99999) {
    fail("invalid cycle")
  }
  let descending = match direction {
    None => None
    Some("A") => Some(false)
    Some("D") => Some(true)
    _ => fail("expected A or D")
  }
  let (lower, upper) = period(start, end)
  let (changed_from, changed_to) = period(changed_from, changed_to)
  {
    bounds: box,
    area: near,
    visits_area: near.map(n => n.cell_filter()),
    id,
    cycle,
    descending,
    changed_from,
    changed_to,
    lower,
    upper,
    limit,
    nearest,
    queue: @priority_queue.PriorityQueue([]),
    pending: @buffer.Buffer(),
    commas: FixedArray::make(7, 0),
    track: false,
    tiles: None,
    cache: None,
    has_header: false,
    scanned: 0,
    matched: 0,
    closed: false,
  }
}

///|
fn period(start : String?, end : String?) -> (Double?, Double?) raise {
  let lower = match start {
    None => None
    Some(text) => Some(boundary(text, false))
  }
  let upper = match end {
    None => None
    Some(text) => Some(boundary(text, true))
  }
  if lower is Some(a) && upper is Some(b) && a > b {
    fail("reversed time interval")
  }
  (lower, upper)
}

///|
let header : Bytes = b"file,date,latitude,longitude,ocean,profiler_type,institution,date_update"

///|
fn Scanner::row(
  self : Scanner,
  raw : BytesView,
  ordinal~ : Int32 = 0,
) -> Unit raise {
  let line = raw.strip_suffix(b"\r").unwrap_or(raw)
  if line.length() == 0 {
    return
  }
  if !self.has_header {
    let first = line.strip_prefix(b"\xef\xbb\xbf").unwrap_or(line)
    if first.length() > 0 && first[0] == b'#' {
      return
    }
    guard first == header[:] else { fail("expected GDAC core profile header") }
    self.has_header = true
    return
  }
  let c = self.commas
  let mut count = 0
  for i in 0..<line.length() {
    let ch = line[i]
    if ch == b',' {
      guard count < 7 else { fail("extra column") }
      c[count] = i
      count += 1
    } else if ch < b' ' || ch > b'~' || ch == b'"' {
      fail("expected unquoted ASCII")
    }
  }
  guard count == 7 else { fail("missing column") }
  let file = line[:c[0]]
  let key = file_key(file)
  let date = line[c[0] + 1:c[1]]
  let y = line[c[1] + 1:c[2]]
  let x = line[c[2] + 1:c[3]]
  let updated = line[c[6] + 1:]
  let revision = timestamp(updated)
  let dated = date.length() != 0
  let stamp = if dated { timestamp(date) } else { 100000000000000.0 }
  guard (y.length() == 0) == (x.length() == 0) else {
    fail("incomplete position")
  }
  let lat = if y.length() == 0 { 999.0 } else { coordinate(y) }
  let raw_lon = if x.length() == 0 { 999.0 } else { coordinate(x) }
  let mapped = lat.abs() <= 90 && raw_lon >= -180 && raw_lon <= 360
  let wrapped = mapped && raw_lon > 180
  let lon = if wrapped {
    // Subtract on the decimal grid, keeping points on closed boundaries.
    ((raw_lon * 1000000.0).round() - 360000000.0) / 1000000.0
  } else {
    raw_lon
  }
  guard self.scanned < 2147483647 else { fail("too many index records") }
  self.scanned += 1
  if self.tiles is Some(tiles) {
    let index = if mapped { cell(lon, lat) } else { UNLOCATED }
    tiles[index].append(self.scanned, line)
    return
  }
  if self.cache is Some(writer) {
    let index = if mapped { cell(lon, lat) } else { UNLOCATED }
    writer.append(
      line,
      cache_id(key.wmo),
      if dated {
        day_code(stamp)
      } else {
        0
      },
      day_code(revision),
      index,
    )
    return
  }
  if self.id is Some(id) && id[:] != key.wmo {
    return
  }
  if self.cycle is Some(n) && n != key.cycle {
    return
  }
  if self.descending is Some(d) && d != key.descending {
    return
  }
  if self.changed_from is Some(a) && revision < a {
    return
  }
  if self.changed_to is Some(b) && revision > b {
    return
  }
  if self.lower is Some(low) && (!dated || stamp < low) {
    return
  }
  if self.upper is Some(high) && (!dated || stamp > high) {
    return
  }
  if self.bounds is Some(extent) && (!mapped || !extent.contains(lon, lat)) {
    return
  }
  let distance_km = match self.area {
    None => None
    Some(circle) => {
      guard mapped &&
        circle.distance_km(lon, lat) is Some(d) &&
        d <= circle.radius_km else {
        return
      }
      Some(d)
    }
  }
  self.matched += 1
  if self.limit == 0 {
    return
  }
  let sequence = if ordinal == 0 { self.scanned } else { ordinal }
  let km = if self.nearest { distance_km.unwrap() } else { 0.0 }
  // Reject worse distances or times before decoding strings. A missing time
  // sorts after every valid time, including in descending timestamp order.
  let time = if self.nearest && dated { -stamp } else { stamp }
  let full = self.queue.length() == self.limit
  if full &&
    self.queue.peek() is Some(last) &&
    (km > last.rank.km || (km == last.rank.km && time > last.rank.stamp)) {
    return
  }
  let path = if self.nearest { @utf8.decode(file) } else { "" }
  let rank : Rank = { km, stamp: time, path, sequence, }
  if full {
    if self.queue.peek() is Some(last) && rank >= last.rank {
      return
    }
    ignore(self.queue.pop())
  }
  let item : Entry = {
    file: if self.nearest {
      path
    } else {
      @utf8.decode(file)
    },
    wmo: @utf8.decode(key.wmo),
    cycle: key.cycle,
    mode: if key.delayed {
      "D"
    } else {
      "R"
    },
    direction: if key.descending {
      "D"
    } else {
      "A"
    },
    observed: if dated {
      Some(@utf8.decode(date))
    } else {
      None
    },
    updated: @utf8.decode(updated),
    lat: if mapped {
      Some(lat)
    } else {
      None
    },
    lon: if mapped {
      Some(lon)
    } else {
      None
    },
    wrapped,
    distance_km,
  }
  self.queue.push({ rank, item, })
}

///|
/// Accept arbitrary chunks including split CRLF sequences. A validation
/// failure closes the scanner so it cannot return a partial answer.
/// The maximum line length is 4096 bytes excluding LF.
pub fn Scanner::push(self : Scanner, chunk : Bytes) -> Unit raise {
  guard !self.closed else { fail("index scanner closed") }
  self.closed = true
  let mut start = 0
  for i in 0..<chunk.length() {
    if chunk[i] != b'\n' {
      continue
    }
    guard i - start <= 4096 - self.pending.length() else {
      fail("index line too long")
    }
    if self.pending.is_empty() {
      self.row(chunk[start:i])
    } else {
      self.pending.write_bytes(chunk[start:i])
      self.row(self.pending.to_bytes())
      self.pending.reset()
    }
    start = i + 1
  }
  if start < chunk.length() {
    guard chunk.length() - start <= 4096 - self.pending.length() else {
      fail("index line too long")
    }
    self.pending.write_bytes(chunk[start:])
  }
  self.closed = false
}

///|
/// Finish once. Distance ties use newest observation, then ASCII file path.
/// matched includes hits beyond the output limit.
pub fn Scanner::finish(self : Scanner) -> ResultSet raise {
  guard !self.closed else { fail("index scanner closed") }
  self.closed = true
  if !self.pending.is_empty() {
    self.row(self.pending.to_bytes())
  }
  guard self.has_header else { fail("missing GDAC core profile header") }
  let rows = []
  while self.queue.pop() is Some(hit) {
    rows.push(hit.item)
  }
  rows.rev_in_place()
  guard !self.track || self.matched == rows.length() else {
    fail("Track exceeds record limit.")
  }
  {
    scanned: self.scanned,
    matched: self.matched,
    rows,
    track: self.track,
    nearest: self.nearest,
  }
}
