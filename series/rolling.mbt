///|
/// Split by observed timestamps, preserving the actual month of each held-out hour.
fn validation_windows(
  rows : Array[Hour],
  visit : (Int32, Array[@tides.Sample], Array[@tides.Sample], Array[Int32]) -> Unit,
) -> (Int32, Int32) raise {
  let epoch = rows[0].tick
  let hours = rows[rows.length() - 1].tick - epoch + 1
  guard hours >= 936 && hours <= 100000 else {
    fail("Expected 39 days to 100000 hours of station coverage.")
  }
  let weeks = (hours - 768) / 168
  let mut cursor = 0
  for i in 0..<weeks {
    let start = epoch + i * 168
    let train : Array[@tides.Sample] = []
    let indices = []
    let hold : Array[@tides.Sample] = []
    while cursor < rows.length() && rows[cursor].tick < start {
      cursor += 1
    }
    for j = cursor; j < rows.length(); j = j + 1 {
      let h = rows[j].tick - start
      if h >= 936 {
        break
      }
      guard rows[j].level is Some(level_m) else { continue }
      let p : @tides.Sample = { hours: h.to_double(), level_m, }
      if h < 768 {
        train.push(p)
      } else {
        hold.push(p)
        indices.push(j)
      }
    }
    visit(i, train, hold, indices)
  }
  (weeks, (hours - 768) % 168)
}

///|
/// Each validation week uses only the preceding 32 days at that station.
/// Anchor windows to elapsed UTC hours, never to the number of usable rows.
fn weekly_scores(
  station : String,
  rows : Array[Hour],
  out : Array[Json],
  detail : Bool,
) -> Json raise {
  let mut used = 0
  let mut scored = 0
  let mut squares = 0.0
  let mut absolute = 0.0
  let mut bias = 0.0
  let (weeks, tail) = validation_windows(rows, fn(i, train, hold, _) {
    let (status, metrics) = if @tides.fit(train) is Some(model) {
      if @tides.evaluate(model, hold) is Some(score) {
        let n = score.count.to_double()
        used += 1
        scored += score.count
        squares += score.rmse_m * score.rmse_m * n
        bias += score.bias_m * n
        absolute += score.mae_m * n
        let errors : Json = {
          "bias_m": Json(score.bias_m),
          "mae_m": Json(score.mae_m),
          "rmse_m": Json(score.rmse_m),
        }
        ("ok", errors)
      } else {
        ("unscored", Json::null())
      }
    } else {
      ("no_fit", Json::null())
    }
    if detail {
      out.push({
        "kind": "tide_week",
        "station": Json(station),
        "epoch_utc": Json(rows[0].utc),
        "test_offset_hours": Json(i * 168 + 768),
        "training": Json(train.length()),
        "holdout": Json(hold.length()),
        "status": Json(status),
        "errors": metrics,
      })
    }
  })
  let n = scored.to_double()
  let errors : Json = if scored == 0 {
    Json::null()
  } else {
    {
      "bias_m": Json(bias / n),
      "mae_m": Json(absolute / n),
      "rmse_m": Json((squares / n).sqrt()),
    }
  }
  {
    "station": Json(station),
    "epoch_utc": Json(rows[0].utc),
    "weeks": Json(weeks),
    "scored_weeks": Json(used),
    "evaluated": Json(scored),
    "tail_hours": Json(tail),
    "errors": errors,
  }
}

///|
fn backtest(files : Array[String], detail : Bool) -> Array[Json] raise {
  guard files.length() >= 1 && files.length() <= 8 else {
    fail("Expected 1 to 8 hourly station files.")
  }
  let seen : Map[String, Bool] = Map([])
  let out = [Json::null()]
  let stations = []
  for text in files {
    let doc = @json.parse(text, reject_duplicate_keys=true, max_nesting_depth=8)
    let station = text_field(field(doc, "metadata"), "id")
    guard station.trim() == station[:] &&
      !station.is_empty() &&
      station.length() <= 16 &&
      !seen.contains(station) else {
      fail("Expected distinct station identifiers.")
    }
    seen[station] = true
    stations.push(weekly_scores(station, hourly(doc, true), out, detail))
  }
  out[0] = {
    "kind": "backtest",
    "training_days": 32,
    "test_days": 7,
    "stations": Json::array(stations),
  }
  out
}
