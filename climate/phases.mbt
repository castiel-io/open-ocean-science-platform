///|
#derive(Eq)
pub(all) enum Phase {
  Warm
  Cold
  Unmarked
  Missing
}

///|
pub extend Phase with Eq::{not_equal, equal}

///|
/// Values are overlapping three-month means, ordered by center month.
/// Store published anomalies in tenths of a degree Celsius. A missing
/// month must be represented explicitly and interrupts an episode.
pub fn classify(tenths : Array[Int32?]) -> Array[Phase] {
  let labels = Array::make(tenths.length(), Unmarked)
  let mut start = 0
  let mut previous = Unmarked
  for i, v in tenths {
    let phase = match v {
      None => Missing
      Some(t) => if t >= 5 { Warm } else if t <= -5 { Cold } else { Unmarked }
    }
    if phase != previous {
      previous = phase
      start = i
    }
    if phase == Missing {
      labels[i] = Missing
    } else if phase != Unmarked && i - start >= 4 {
      if i - start == 4 {
        for j in start..<i {
          labels[j] = phase
        }
      }
      labels[i] = phase
    }
  }
  labels
}

///|
/// Read comma-separated Celsius values at the published 0.1 degree resolution.
pub fn parse_seasons(text : String) -> Array[Int32?] raise {
  let out : Array[Int32?] = []
  for token in text.split(",") {
    let value = token.trim()
    if value == "NA" {
      out.push(None)
      continue
    }
    let x = @string.parse_double(value) * 10.0
    guard x.abs() <= 100.0 && x == x.round() else {
      fail("expected tenths in [-10,10] or NA")
    }
    out.push(Some(x.to_int()))
  }
  out
}
