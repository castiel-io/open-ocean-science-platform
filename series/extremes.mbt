///|
priv struct TailCount {
  mut starts : Int32
  mut days : Int32
  mut ungraded : Int32
  counts : Array[Int32]
}

///|
fn TailCount::new() -> TailCount {
  { starts: 0, days: 0, ungraded: 0, counts: Array::make(4, 0), }
}

///|
fn TailCount::report(self : TailCount) -> Json {
  {
    "starts": Json(self.starts),
    "event_days": Json(self.days),
    "category_days": Json(self.counts),
    "ungraded_days": Json(self.ungraded),
    "bridge_days": Json(
      self.days - self.ungraded - self.counts.fold(init=0, fn(a, b) { a + b }),
    ),
  }
}

///|
/// Input values are signed toward the tail. Called only on days strictly
/// beyond the threshold. A flat or inverted reference has no usable scale.
fn severity(anomaly : Double, scale : Double) -> Int32 {
  if scale <= 1.0e-10 {
    return 0
  }
  for k = 4; k >= 2; k = k - 1 {
    if anomaly + 1.0e-10 >= k.to_double() * scale {
      return k
    }
  }
  1
}

///|
fn tail_events(
  rows : Array[SeaDay],
  cycle : Array[Season],
  cold : Bool,
  years : Array[Int32],
  counts : Array[TailCount],
  detail : Bool,
  output : Array[Json],
) -> Int32 {
  let sign = if cold { -1.0 } else { 1.0 }
  let exceed = rows.map(fn(r) {
    r.temp is Some(t) && sign * (t - at_day(cycle, r.slot).limit) > 1.0e-10
  })
  let spans = episodes(rows, exceed)
  for span in spans {
    let (a, b) = span
    counts[years[a]].starts += 1
    let mut best = 0
    let mut peak = a
    let mut max_signed = -100.0
    let mut total = 0.0
    let mut hits = 0
    let mut unknown = 0
    for i in a..<b {
      let year = counts[years[i]]
      year.days += 1
      let s = at_day(cycle, rows[i].slot)
      let anomaly = rows[i].temp.unwrap() - s.normal
      total += anomaly
      if sign * anomaly > max_signed {
        max_signed = sign * anomaly
        peak = i
      }
      if exceed[i] {
        hits += 1
        let cat = severity(sign * anomaly, sign * (s.limit - s.normal))
        if cat == 0 {
          unknown += 1
          year.ungraded += 1
        } else {
          year.counts[cat - 1] += 1
          if cat > best {
            best = cat
          }
        }
      }
    }
    if detail {
      output.push({
        "kind": "marine_extreme",
        "tail": if cold {
          "cold"
        } else {
          "heat"
        },
        "start": Json(rows[a].stamp),
        "end": Json(rows[b - 1].stamp),
        "duration_days": Json(b - a),
        "threshold_days": Json(hits),
        "peak_date": Json(rows[peak].stamp),
        "peak_anomaly_c": Json(sign * max_signed),
        "cumulative_c_days": Json(total),
        "max_category": if unknown > 0 {
          Json::null()
        } else {
          Json(best)
        },
        "ungraded_days": Json(unknown),
      })
    }
  }
  spans.length()
}

///|
/// Split event days at UTC year boundaries. Count a start only once and
/// report coverage even for whole missing years between the first and last date.
fn marine_extremes(
  base : String,
  study : String,
  detail : Bool,
) -> Array[Json] raise {
  let history = daily_sst(base, true)
  let rows = daily_sst(study, false)
  let end = history[history.length() - 1]
  guard rows[0].day > end.day else {
    fail("Study period must follow the reference period.")
  }
  let first = digits(rows[0].stamp[:4])
  let last = rows[rows.length() - 1]
  let n = digits(last.stamp[:4]) - first + 1
  let years = []
  let valid = Array::make(n, 0)
  for r in rows {
    let y = digits(r.stamp[:4]) - first
    years.push(y)
    if r.temp is Some(_) {
      valid[y] += 1
    }
  }
  let heat = Array::makei(n, fn(_) { TailCount::new() })
  let cold = Array::makei(n, fn(_) { TailCount::new() })
  let output = [Json::null()]
  let high = tail_events(
    rows,
    seasonal_cycle(history),
    false,
    years,
    heat,
    detail,
    output,
  )
  let low = tail_events(
    rows,
    seasonal_cycle(history, cold=true),
    true,
    years,
    cold,
    detail,
    output,
  )
  let annual = []
  for i in 0..<n {
    let y = first + i
    let start = if i == 0 {
      rows[0].day
    } else {
      minute("\{y}-01-01 00:00") / 1440
    }
    let stop = if i + 1 == n {
      last.day + 1
    } else {
      minute("\{y+1}-01-01 00:00") / 1440
    }
    let row : Json = {
      "year": Json(y),
      "valid_days": Json(valid[i]),
      "missing_days": Json(stop - start - valid[i]),
      "heat": heat[i].report(),
      "cold": cold[i].report(),
    }
    annual.push(row)
  }
  output[0] = {
    "kind": "marine_extremes",
    "baseline_start": Json(history[0].stamp),
    "baseline_end": Json(end.stamp),
    "start": Json(rows[0].stamp),
    "end": Json(last.stamp),
    "heat_events": Json(high),
    "cold_events": Json(low),
    "annual": Json::array(annual),
  }
  output
}
