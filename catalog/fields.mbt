///|
/// Parse a nonempty, bounded decimal integer without accepting signs or separators.
fn decimal(s : BytesView) -> Int32 raise {
  guard s.length() > 0 && s.length() <= 9 else { fail("invalid integer") }
  let mut value = 0
  for i in 0..<s.length() {
    let d = s[i].to_int() - 48
    guard d >= 0 && d <= 9 else { fail("invalid digit") }
    value = value * 10 + d
  }
  value
}

///|
/// Fourteen decimal digits fit exactly in a Double on all three targets.
fn timestamp(s : BytesView) -> Double raise {
  guard s.length() == 14 else { fail("expected YYYYMMDDhhmmss") }
  let day = decimal(s[:8])
  let clock = decimal(s[8:])
  let y = day / 10000
  let m = day / 100 % 100
  let d = day % 100
  let days = match m {
    2 => if y % 4 == 0 && (y % 100 != 0 || y % 400 == 0) { 29 } else { 28 }
    4 | 6 | 9 | 11 => 30
    _ => 31
  }
  guard y > 0 &&
    m >= 1 &&
    m <= 12 &&
    d >= 1 &&
    d <= days &&
    clock / 10000 < 24 &&
    clock / 100 % 100 < 60 &&
    clock % 100 < 60 else {
    fail("invalid UTC timestamp")
  }
  day.to_double() * 1000000.0 + clock.to_double()
}

///|
fn boundary(text : String, last : Bool) -> Double raise {
  if text.length() == 10 && text[4] == '-' && text[7] == '-' {
    let day = text[:4].to_owned() + text[5:7].to_owned() + text[8:].to_owned()
    let suffix = if last { "235959" } else { "000000" }
    timestamp(@utf8.encode(day + suffix))
  } else {
    guard text.length() == 14 else {
      fail("expected YYYY-MM-DD or YYYYMMDDhhmmss")
    }
    timestamp(@utf8.encode(text))
  }
}

///|
/// Read signed decimal degrees, preserving the exact decimal grid for comparisons.
fn coordinate(s : BytesView) -> Double raise {
  guard s.length() > 0 else { fail("missing coordinate") }
  let neg = s[0] == b'-'
  let first = if neg || s[0] == b'+' { 1 } else { 0 }
  let mut point = first
  while point < s.length() && s[point] != b'.' {
    point += 1
  }
  let whole = decimal(s[first:point])
  let mut value = whole.to_double()
  if point < s.length() {
    let fraction = s[point + 1:]
    guard fraction.length() <= 6 else { fail("invalid decimal degrees") }
    let mut scale = 1.0
    for _ in 0..<fraction.length() {
      scale *= 10.0
    }
    value = (value * scale + decimal(fraction).to_double()) / scale
  }
  if neg {
    -value
  } else {
    value
  }
}

///|
fn identifier(s : BytesView) -> Unit raise {
  guard (s.length() == 5 || s.length() == 7) && decimal(s) > 0 else {
    fail("expected a five- or seven-digit WMO number")
  }
}

///|
priv struct FileKey {
  wmo : BytesView
  cycle : Int32
  delayed : Bool
  descending : Bool
}

///|
/// A GDAC core path is relative to dac/. Reject other file families and
/// inconsistent float IDs before exposing a locator to a caller.
fn file_key(path : BytesView) -> FileKey raise {
  guard path.find(b"/") is Some(n) && n > 0 && n <= 32 else {
    fail("invalid data centre")
  }
  for i in 0..<n {
    let c = path[i]
    guard c >= b'a' && c <= b'z' else { fail("invalid data centre") }
  }
  let rest = path[n + 1:]
  guard rest.find(b"/") is Some(k) else { fail("missing float ID") }
  let id = rest[:k]
  identifier(id)
  guard rest[k:].strip_prefix(b"/profiles/") is Some(name) &&
    name.strip_suffix(b".nc") is Some(stem) &&
    stem.length() >= k + 5 &&
    (stem[0] == b'D' || stem[0] == b'R') &&
    stem[1:k + 1] == id &&
    stem[k + 1] == b'_' else {
    fail("invalid core profile path")
  }
  let descending = stem[stem.length() - 1] == b'D'
  let end = if descending { stem.length() - 1 } else { stem.length() }
  let code = stem[k + 2:end]
  guard code.length() >= 3 &&
    code.length() <= 5 &&
    (code.length() == 3 || code[0] != b'0') else {
    fail("invalid cycle")
  }
  { wmo: id, cycle: decimal(code), delayed: stem[0] == b'D', descending, }
}
