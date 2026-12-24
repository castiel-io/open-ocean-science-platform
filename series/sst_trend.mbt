///|
/// Annual samples stay at their actual UTC year offsets. Missing years
/// contribute neither a zero anomaly nor a compressed time interval.
fn decadal(values : Array[Double?], first : Int32) -> Json {
  let mut n = 0
  let mut mean_x = 0.0
  let mut mean_y = 0.0
  let mut xx = 0.0
  let mut xy = 0.0
  let mut begin = Json::null()
  let mut end = Json::null()
  for i, value in values {
    guard value is Some(y) else { continue }
    if n == 0 {
      begin = Json(first + i)
    }
    end = Json(first + i)
    n += 1
    let x = i.to_double()
    let dx = x - mean_x
    mean_x += dx / n.to_double()
    mean_y += (y - mean_y) / n.to_double()
    xx += dx * (x - mean_x)
    xy += dx * (y - mean_y)
  }
  {
    "years": Json(n),
    "first_year": begin,
    "last_year": end,
    "mean": if n == 0 {
      Json::null()
    } else {
      Json(mean_y)
    },
    "per_decade": if n < 3 {
      Json::null()
    } else {
      Json(10.0 * xy / xx)
    },
  }
}

///|
fn month_days(y : Int32, m : Int32) -> Int32 {
  if m == 1 && y % 4 == 0 && (y % 100 != 0 || y % 400 == 0) {
    return 29
  }
  [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][m]
}

///|
fn period_mean(
  months : Array[Double?],
  start : Int32,
  length : Int32,
) -> Double? {
  guard start >= 0 && start + length <= months.length() else { return None }
  let mut sum = 0.0
  for j in start..<(start + length) {
    guard months[j] is Some(t) else { return None }
    sum += t
  }
  Some(sum / length.to_double())
}

///|
/// Compare equal-weight calendar months to the same daily reference
/// used for extreme events. For event-day totals require full years.
fn sst_trend(base : String, study : String, detail : Bool) -> Array[Json] raise {
  let history = daily_sst(base, true)
  let rows = daily_sst(study, false)
  let ref_end = history[history.length() - 1]
  guard rows[0].day > ref_end.day else {
    fail("Study period must follow the reference period.")
  }
  let first = digits(rows[0].stamp[:4])
  let n = digits(rows[rows.length() - 1].stamp[:4]) - first + 1
  let normal = seasonal_cycle(history)
  let counts = Array::make(12 * n, 0)
  let sums = Array::make(12 * n, 0.0)
  let years = []
  for r in rows {
    let y = digits(r.stamp[:4]) - first
    years.push(y)
    if r.temp is Some(t) {
      let j = 12 * y + digits(r.stamp[5:7]) - 1
      counts[j] += 1
      sums[j] += t - at_day(normal, r.slot).normal
    }
  }
  let heat = Array::makei(n, fn(_) { TailCount::new() })
  let cold = Array::makei(n, fn(_) { TailCount::new() })
  ignore(tail_events(rows, normal, false, years, heat, false, []))
  ignore(
    tail_events(
      rows,
      seasonal_cycle(history, cold=true),
      true,
      years,
      cold,
      false,
      [],
    ),
  )
  let monthly = Array::makei(12 * n, fn(i) {
    if 5 * counts[i] >= 4 * month_days(first + i / 12, i % 12) {
      Some(sums[i] / counts[i].to_double())
    } else {
      None
    }
  })
  let annual = []
  let hot = []
  let cool = []
  let quarters : Array[Array[Double?]] = Array::makei(4, fn(_) { [] })
  let out = [Json::null()]
  for i in 0..<n {
    let offset = 12 * i
    let mut complete = true
    let mut valid = 0
    for m in 0..<12 {
      let k = counts[offset + m]
      valid += k
      if k != month_days(first + i, m) {
        complete = false
      }
    }
    annual.push(period_mean(monthly, offset, 12))
    hot.push(if complete { Some(heat[i].days.to_double()) } else { None })
    cool.push(if complete { Some(cold[i].days.to_double()) } else { None })
    for q in 0..<4 {
      quarters[q].push(period_mean(monthly, offset + 3 * q - 1, 3))
    }
    if detail {
      out.push({
        "kind": "sst_year",
        "year": Json(first + i),
        "valid_days": Json(valid),
        "monthly_c": Json::array(
          Array::makei(12, m => number(monthly[offset + m])),
        ),
        "monthly_days": Json(Array::makei(12, m => counts[offset + m])),
        "anomaly_c": number(annual[i]),
        "seasonal_c": Json::array(quarters.map(x => number(x[i]))),
        "heat_days": number(hot[i]),
        "cold_days": number(cool[i]),
      })
    }
  }
  out[0] = {
    "kind": "sst_trend",
    "baseline_start": Json(history[0].stamp),
    "baseline_end": Json(ref_end.stamp),
    "start": Json(rows[0].stamp),
    "end": Json(rows[rows.length() - 1].stamp),
    "annual_c": decadal(annual, first),
    "seasons": ["DJF", "MAM", "JJA", "SON"],
    "seasonal_c": Json::array(quarters.map(x => decadal(x, first))),
    "heat_days": decadal(hot, first),
    "cold_days": decadal(cool, first),
  }
  out
}
