// Classic CDF-1 and CDF-2 (64-bit offsets), both big-endian.
// https://docs.unidata.ucar.edu/netcdf-c/current/file_format_specifications.html

///|
const LIMIT : Int32 = 16777216

///|
priv struct Header {
  data : Bytes
  mut cursor : Int32
  mut attributes_left : Int32
}

///|
priv struct Attribute {
  kind : Int32
  offset : Int32
  count : Int32
}

///|
priv struct Column {
  axes : Array[String]
  record : Bool
  kind : Int32
  offset : Int32
  size : Int32
  payload : Int32
  attributes : Map[String, Attribute]
}

///|
priv struct File {
  bytes : Bytes
  sizes : Map[String, Int32]
  columns : Map[String, Column]
  profile_stride : Int32
  records : Int32
  record_stride : Int32
}

///|
fn be32(b : Bytes, i : Int32) -> Int32 {
  (b[i].to_int() << 24) |
  (b[i + 1].to_int() << 16) |
  (b[i + 2].to_int() << 8) |
  b[i + 3].to_int()
}

///|
fn real32(b : Bytes, i : Int32) -> Double {
  Float::reinterpret_from_int(be32(b, i)).to_double()
}

///|
fn real64(b : Bytes, i : Int32) -> Double {
  let hi = be32(b, i).to_int64() << 32
  let lo = be32(b, i + 4).reinterpret_as_uint().to_int64()
  (hi | lo).reinterpret_as_double()
}

///|
fn Header::number(self : Header, max : Int32) -> Int32 raise {
  guard self.cursor <= self.data.length() - 4 else { fail("truncated header") }
  let n = be32(self.data, self.cursor)
  guard n >= 0 && n <= max else { fail("unsupported CDF count or offset") }
  self.cursor += 4
  n
}

///|
fn Header::list(self : Header, tag : Int32, max : Int32) -> Int32 raise {
  let code = self.number(12)
  let n = self.number(max)
  guard code == tag || (code == 0 && n == 0) else { fail("invalid CDF list") }
  n
}

///|
fn padded(n : Int32) -> Int32 {
  (n + 3) / 4 * 4
}

///|
fn Header::take(self : Header, n : Int32) -> Int32 raise {
  let start = self.cursor
  let size = padded(n)
  guard size <= self.data.length() - start else {
    fail("truncated header data")
  }
  for i in (start + n)..<(start + size) {
    guard self.data[i] == 0 else { fail("nonzero header padding") }
  }
  self.cursor += size
  start
}

///|
fn Header::name(self : Header) -> String raise {
  let n = self.number(256)
  guard n > 0 else { fail("empty CDF identifier") }
  let start = self.take(n)
  for i in start..<(start + n) {
    let c = self.data[i]
    guard (c >= b'A' && c <= b'Z') ||
      (c >= b'a' && c <= b'z') ||
      (c >= b'0' && c <= b'9') ||
      c == b'_' ||
      c == b'.' ||
      c == b'-' else {
      fail("unsupported CDF identifier")
    }
  }
  @utf8.decode(self.data[start:start + n])
}

///|
fn width(kind : Int32) -> Int32 raise {
  match kind {
    1 | 2 => 1
    3 => 2
    4 | 5 => 4
    6 => 8
    _ => fail("invalid CDF type")
  }
}

///|
fn Header::attributes(self : Header) -> Map[String, Attribute] raise {
  let n = self.list(12, 256)
  guard n <= self.attributes_left else { fail("too many attributes") }
  self.attributes_left -= n
  let result : Map[String, Attribute] = Map([])
  for _ in 0..<n {
    let key = self.name()
    guard !result.contains(key) else { fail("duplicate attribute") }
    let kind = self.number(6)
    let w = width(kind)
    let count = self.number(LIMIT / w)
    let offset = self.take(w * count)
    result[key] = { kind, offset, count, }
  }
  result
}

///|
fn parse_file(data : Bytes, allow_packed~ : Bool = false) -> File raise {
  let wide = data.has_prefix(b"CDF\x02")
  guard data.length() <= LIMIT && (wide || data.has_prefix(b"CDF\x01")) else {
    fail("expected CDF-1 or CDF-2, at most 16 MiB")
  }
  let h : Header = { data, cursor: 4, attributes_left: 4096, }
  let records = h.number(LIMIT)
  let dims : Array[String] = []
  let sizes : Map[String, Int32] = Map([])
  let mut unlimited = false
  let dim_count = h.list(10, 64)
  for _ in 0..<dim_count {
    let key = h.name()
    let n = h.number(LIMIT)
    guard !sizes.contains(key) && (n != 0 || !unlimited) else {
      fail("invalid dimensions")
    }
    if n == 0 {
      unlimited = true
    }
    sizes[key] = n
    dims.push(key)
  }
  ignore(h.attributes())
  let columns : Map[String, Column] = Map([])
  let fixed : Array[Column] = []
  let record_fields : Array[Column] = []
  let count = h.list(11, 256)
  for _ in 0..<count {
    let key = h.name()
    guard !columns.contains(key) else { fail("duplicate variable") }
    let axes : Array[String] = []
    let mut elements = 1
    let mut record = false
    let rank = h.number(16)
    for i in 0..<rank {
      let id = h.number(dim_count - 1)
      let axis = dims[id]
      axes.push(axis)
      let n = sizes[axis]
      if n == 0 {
        guard i == 0 else { fail("misplaced record dimension") }
        record = true
      } else {
        guard elements <= LIMIT / n else { fail("variable shape too large") }
        elements *= n
      }
    }
    let attributes = h.attributes()
    guard allow_packed ||
      (
        !attributes.contains("scale_factor") &&
        !attributes.contains("add_offset")
      ) else {
      fail("packed variables are unsupported")
    }
    let kind = h.number(6)
    let w = width(kind)
    guard elements <= LIMIT / w else { fail("variable too large") }
    let payload = elements * w
    let size = h.number(LIMIT)
    // A 64-bit begin field must still fit the same bounded input.
    // Check its upper half explicitly before reading the lower half.
    if wide {
      ignore(h.number(0))
    }
    let offset = h.number(LIMIT)
    guard size == padded(payload) && offset % 4 == 0 else {
      fail("invalid variable layout")
    }
    let c : Column = { axes, record, kind, offset, size, payload, attributes, }
    columns[key] = c
    if record {
      record_fields.push(c)
    } else {
      fixed.push(c)
    }
  }
  // CDF permits record declarations mixed with fixed ones, while the data
  // region stores all fixed arrays first, then interleaved record slabs.
  let mut end = h.cursor
  for c in fixed {
    guard c.offset >= end && c.size <= data.length() - c.offset else {
      fail("overlapping or truncated fixed variable")
    }
    end = c.offset + c.size
  }
  let mut profile_stride = 0
  let mut record_stride = 0
  if record_fields.is_empty() {
    guard records == 0 else { fail("record count without variables") }
  } else {
    let first = record_fields[0].offset
    guard first >= end && first <= data.length() else {
      fail("invalid record start")
    }
    let mut stride = 0
    for c in record_fields {
      guard c.offset == first + stride && c.size <= LIMIT - stride else {
        fail("invalid record layout")
      }
      stride += c.size
    }
    if record_fields.length() == 1 {
      stride = record_fields[0].payload
    }
    guard records <= (data.length() - first) / stride else {
      fail("truncated record data")
    }
    record_stride = stride
    // Only N_PROF may be unlimited for decoded fields. History variables
    // can still be records when all profile fields use fixed dimensions.
    if sizes.get("N_PROF") == Some(0) {
      guard records * stride == data.length() - first else {
        fail("unexpected trailing profile data")
      }
      profile_stride = stride
      sizes["N_PROF"] = records
    }
  }
  { bytes: data, sizes, columns, profile_stride, records, record_stride, }
}
