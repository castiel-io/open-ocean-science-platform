///|
priv struct SeaDay {
  stamp : String
  day : Int32
  slot : Int32
  temp : Double?
}

///|
/// UTC date in a 365-day seasonal calendar. Label the leap day separately.
fn daily_sst(text : String, baseline : Bool) -> Array[SeaDay] raise {
  let rows : Array[SeaDay] = []
  let mut header = false
  for raw in text.trim().split("\n") {
    let line = raw.trim()
    if !header {
      guard line == "date,sst_c" else { fail("Expected date,sst_c.") }
      header = true
      continue
    }
    guard rows.length() < 100000 &&
      line.length() <= 42 &&
      line.split_once(",") is Some((date, value)) &&
      date.length() == 10 else {
      fail("Expected up to 100000 daily SST records.")
    }
    let stamp = date.to_owned()
    let day = minute(stamp + " 00:00") / 1440
    if !rows.is_empty() {
      let gap = day - rows[rows.length() - 1].day
      guard gap > 0 && (!baseline || gap == 1) else {
        fail("Expected increasing dates and a continuous reference period.")
      }
    }
    let slot = if date[5:] == "02-29" {
      -1
    } else {
      let month = digits(date[5:7])
      [0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334][month - 1] +
      digits(date[8:]) -
      1
    }
    let temp = if !baseline && value.is_empty() {
      None
    } else {
      let t = decimal(value)
      guard t >= -3 && t <= 45 else { fail("Expected SST in degrees Celsius.") }
      Some(t)
    }
    rows.push({ stamp, day, slot, temp, })
  }
  guard !rows.is_empty() else { fail("Missing daily SST data.") }
  if baseline {
    let start = rows[0].stamp
    let end = rows[rows.length() - 1].stamp
    guard start[5:] == "01-01" &&
      end[5:] == "12-31" &&
      digits(end[:4]) - digits(start[:4]) == 29 else {
      fail("Use exactly 30 complete calendar years for the baseline.")
    }
  }
  rows
}

///|
priv struct Season {
  normal : Double
  limit : Double
}

///|
/// Pool the eleven neighbouring calendar days across all reference years.
/// Linear sample quantile (type 7), then 31-day circular smoothing.
fn seasonal_cycle(rows : Array[SeaDay], cold~ : Bool = false) -> Array[Season] {
  let pools : Array[Array[Double]] = Array::makei(365, fn(_) { [] })
  for r in rows {
    if r.slot >= 0 {
      for j in 0..<11 {
        pools[(r.slot + 360 + j) % 365].push(r.temp.unwrap())
      }
    }
  }
  let raw = pools.map(fn(v) {
    v.sort()
    let k = (if cold { 1 } else { 9 }) * (v.length() - 1)
    let i = k / 10
    let q = v[i] + (v[i + 1] - v[i]) * (k % 10).to_double() / 10
    let sum = v.fold(init=0.0, fn(a, b) { a + b })
    Season::{ normal: sum / v.length().to_double(), limit: q, }
  })
  Array::makei(365, fn(i) {
    let mut sum = 0.0
    let mut lim = 0.0
    for j in 0..<31 {
      let s = raw[(i + 350 + j) % 365]
      sum += s.normal
      lim += s.limit
    }
    Season::{ normal: sum / 31, limit: lim / 31, }
  })
}

///|
fn at_day(cycle : Array[Season], slot : Int32) -> Season {
  if slot >= 0 {
    return cycle[slot]
  }
  {
    normal: (cycle[58].normal + cycle[59].normal) / 2,
    limit: (cycle[58].limit + cycle[59].limit) / 2,
  }
}

///|
/// Require five days strictly beyond the threshold before merging. A missing date or
/// reading is a hard break, even in the two-day bridge between episodes.
fn episodes(rows : Array[SeaDay], hot : Array[Bool]) -> Array[(Int32, Int32)] {
  let events : Array[(Int32, Int32)] = []
  let mut i = 0
  while i < rows.length() {
    let a = i
    i += 1
    if !hot[a] {
      continue
    }
    while i < rows.length() && hot[i] && rows[i].day == rows[i - 1].day + 1 {
      i += 1
    }
    if i - a < 5 {
      continue
    }
    if !events.is_empty() {
      let last = events.length() - 1
      let (start, b) = events[last]
      if a - b <= 2 && rows[a].day - rows[b - 1].day == a - b + 1 {
        let mut valid = true
        for j in b..<a {
          if rows[j].temp is None {
            valid = false
          }
        }
        if valid {
          events[last] = (start, i)
          continue
        }
      }
    }
    events.push((a, i))
  }
  events
}

///|
/// Daily, fixed-baseline marine heatwaves. See Hobday et al. (2016),
/// https://doi.org/10.1016/j.pocean.2015.12.014 . All metrics include
/// the valid intervening days of joined events unless explicitly counted.
fn marine_events(
  base : String,
  study : String,
  detail : Bool,
) -> Array[Json] raise {
  let history = daily_sst(base, true)
  let rows = daily_sst(study, false)
  let last = history[history.length() - 1]
  guard rows[0].day > last.day else {
    fail("Study period must follow the reference period.")
  }
  let cycle = seasonal_cycle(history)
  let hot = []
  let anomalies = []
  let mut valid = 0
  let mut above = 0
  let mut total = 0.0
  for r in rows {
    let s = at_day(cycle, r.slot)
    if r.temp is Some(t) {
      let excess = t - s.limit > 1.0e-10
      if excess {
        above += 1
      }
      hot.push(excess)
      valid += 1
      anomalies.push(t - s.normal)
      total += t - s.normal
    } else {
      hot.push(false)
      anomalies.push(0.0)
    }
  }
  let spans = episodes(rows, hot)
  let out = [Json::null()]
  let mut days = 0
  let mut longest = 0
  let mut peak = None
  for span in spans {
    let (a, b) = span
    let mut sum = 0.0
    let mut imax = a
    let mut hits = 0
    for j in a..<b {
      sum += anomalies[j]
      if anomalies[j] > anomalies[imax] {
        imax = j
      }
      if hot[j] {
        hits += 1
      }
    }
    let n = b - a
    days += n
    if n > longest {
      longest = n
    }
    if peak is None || anomalies[imax] > peak.unwrap() {
      peak = Some(anomalies[imax])
    }
    if detail {
      out.push({
        "kind": "marine_event",
        "start": Json(rows[a].stamp),
        "end": Json(rows[b - 1].stamp),
        "duration_days": Json(n),
        "above_days": Json(hits),
        "peak_date": Json(rows[imax].stamp),
        "peak_anomaly_c": Json(anomalies[imax]),
        "mean_anomaly_c": Json(sum / n.to_double()),
        "cumulative_c_days": Json(sum),
      })
    }
  }
  out[0] = {
    "kind": "marine_heatwaves",
    "baseline_start": Json(history[0].stamp),
    "baseline_end": Json(last.stamp),
    "start": Json(rows[0].stamp),
    "end": Json(rows[rows.length() - 1].stamp),
    "valid_days": Json(valid),
    "missing_days": Json(rows[rows.length() - 1].day - rows[0].day + 1 - valid),
    "mean_anomaly_c": number(
      if valid > 0 {
        Some(total / valid.to_double())
      } else {
        None
      },
    ),
    "above_days": Json(above),
    "event_count": Json(spans.length()),
    "event_days": Json(days),
    "longest_days": Json(longest),
    "peak_anomaly_c": number(peak),
  }
  out
}
