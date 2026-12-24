///|
/// A rolling selection uses an elapsed-time grid, including missing hours.
/// Both candidates see exactly the same validation observations. Only the
/// chosen family is refitted, and no holdout value participates in that choice.
priv struct TideChoice {
  status : String
  terms : Int32?
  rmse7 : Double?
  rmse12 : Double?
  model : @tides.Model?
}

///|
fn choose_terms(
  train : Array[@tides.Sample],
  valid : Array[@tides.Sample],
) -> TideChoice {
  let empty : TideChoice = {
    status: "training_coverage",
    terms: None,
    rmse7: None,
    rmse12: None,
    model: None,
  }
  // Require at least 80% usable hours in each fitting and scoring period.
  guard train.length() >= 1152 else { return empty }
  guard valid.length() >= 135 else {
    return { ..empty, status: "validation_coverage", }
  }
  guard @tides.fit(train) is Some(a) && @tides.fit_extended(train) is Some(b) else {
    return { ..empty, status: "fit_failed", }
  }
  guard @tides.evaluate(a, valid) is Some(x) &&
    @tides.evaluate(b, valid) is Some(y) else {
    return { ..empty, status: "validation_failed", }
  }
  let full = train + valid
  let extended = x.rmse_m - y.rmse_m > 1.0e-9
  let model = if extended {
    @tides.fit_extended(full)
  } else {
    @tides.fit(full)
  }
  {
    status: if model is Some(_) {
      "ready"
    } else {
      "refit_failed"
    },
    terms: Some(if extended { 12 } else { 7 }),
    rmse7: Some(x.rmse_m),
    rmse12: Some(y.rmse_m),
    model,
  }
}

///|
/// Accumulate individual-hour moments, not unweighted means of week RMSEs.
priv struct TidePool {
  mut weeks : Int32
  mut hours : Int32
  mut squares : Double
  mut absolute : Double
  mut bias : Double
  mut largest : Double
}

///|
fn TidePool::empty() -> TidePool {
  { weeks: 0, hours: 0, squares: 0, absolute: 0, bias: 0, largest: 0, }
}

///|
fn TidePool::accumulate(self : TidePool, e : @tides.Errors) -> Unit {
  let n = e.count.to_double()
  self.weeks += 1
  self.hours += e.count
  self.squares += n * e.rmse_m * e.rmse_m
  self.absolute += n * e.mae_m
  self.bias += n * e.bias_m
  self.largest = self.largest.max(e.max_abs_m)
}

///|
fn TidePool::errors(self : TidePool) -> Json {
  guard self.hours > 0 else { return Json::null() }
  let n = self.hours.to_double()
  {
    "hours": Json(self.hours),
    "bias_m": Json(self.bias / n),
    "mae_m": Json(self.absolute / n),
    "rmse_m": Json((self.squares / n).sqrt()),
    "max_abs_m": Json(self.largest),
  }
}

///|
fn selection_windows(
  station : String,
  rows : Array[Hour],
  detail : Bool,
) -> Array[Json] raise {
  let week_hours = 7 * 24
  let fit_hours = 60 * 24
  let forecast_start = fit_hours + week_hours
  let stride = 4 * week_hours
  let duration = forecast_start + stride
  let epoch = rows[0].tick
  let hours = rows[rows.length() - 1].tick - epoch + 1
  guard hours >= duration && hours <= 100000 else {
    fail("Expected 95 days to 100000 hours of station coverage.")
  }
  let windows = (hours - forecast_start) / stride
  let out = [Json::null()]
  let all = TidePool::empty()
  let leads = Array::makei(4, fn(_) { TidePool::empty() })
  let mut cursor = 0
  let mut chosen7 = 0
  let mut chosen12 = 0
  let mut refitted = 0
  let mut previous = None
  let mut adjacent = 0
  let mut changes = 0
  let mut complete = 0
  for i in 0..<windows {
    let offset = i * stride
    let start = epoch + offset
    while cursor < rows.length() && rows[cursor].tick < start {
      cursor += 1
    }
    let train : Array[@tides.Sample] = []
    let validation : Array[@tides.Sample] = []
    let holdouts : Array[Array[@tides.Sample]] = Array::makei(4, fn(_) { [] })
    for j = cursor; j < rows.length(); j = j + 1 {
      let h = rows[j].tick - start
      if h >= duration {
        break
      }
      guard rows[j].level is Some(level_m) else { continue }
      let s : @tides.Sample = { hours: h.to_double(), level_m, }
      if h < fit_hours {
        train.push(s)
      } else if h < forecast_start {
        validation.push(s)
      } else {
        holdouts[(h - forecast_start) / week_hours].push(s)
      }
    }
    let choice = choose_terms(train, validation)
    if choice.terms is Some(n) {
      if n == 7 {
        chosen7 += 1
      } else {
        chosen12 += 1
      }
      if previous is Some(prev) {
        adjacent += 1
        if prev != n {
          changes += 1
        }
      }
    }
    previous = choice.terms
    if choice.model is Some(_) {
      refitted += 1
    }
    let checks : Array[Json] = []
    let window = TidePool::empty()
    for k, hold in holdouts {
      let week = TidePool::empty()
      let status = if choice.model is Some(model) {
        if hold.length() < 135 {
          "test_coverage"
        } else if @tides.evaluate(model, hold) is Some(e) {
          all.accumulate(e)
          leads[k].accumulate(e)
          week.accumulate(e)
          window.accumulate(e)
          "ok"
        } else {
          "test_failed"
        }
      } else {
        "no_model"
      }
      if detail {
        checks.push({
          "lead_week": Json(k + 1),
          "test_offset_hours": Json(offset + forecast_start + week_hours * k),
          "observed": Json(hold.length()),
          "status": Json(status),
          "errors": week.errors(),
        })
      }
    }
    if window.weeks == 4 {
      complete += 1
    }
    if detail {
      out.push({
        "kind": "tide_selection_window",
        "start_offset_hours": Json(offset),
        "training": Json(train.length()),
        "validation": Json(validation.length()),
        "validation_rmse7_m": number(choice.rmse7),
        "validation_rmse12_m": number(choice.rmse12),
        "selected_terms": match choice.terms {
          Some(n) => Json(n)
          None => Json::null()
        },
        "model_status": Json(choice.status),
        "scored_weeks": Json(window.weeks),
        "errors": window.errors(),
        "weeks": Json::array(checks),
      })
    }
  }
  let weekly : Array[Json] = []
  for k, lead in leads {
    weekly.push({
      "lead_week": Json(k + 1),
      "scored_weeks": Json(lead.weeks),
      "errors": lead.errors(),
    })
  }
  out[0] = {
    "kind": "tide_selection",
    "station": Json(station),
    "epoch_utc": Json(rows[0].utc),
    "windows": Json(windows),
    "tail_hours": Json((hours - forecast_start) % stride),
    "selected7": Json(chosen7),
    "selected12": Json(chosen12),
    "unselected": Json(windows - chosen7 - chosen12),
    "refitted": Json(refitted),
    "adjacent_selections": Json(adjacent),
    "switches": Json(changes),
    "complete_windows": Json(complete),
    "scored_weeks": Json(all.weeks),
    "errors": all.errors(),
    "leads": Json::array(weekly),
  }
  out
}

///|
fn select_terms(text : String, detail : Bool) -> Array[Json] raise {
  let doc = @json.parse(text, reject_duplicate_keys=true, max_nesting_depth=8)
  let station = text_field(field(doc, "metadata"), "id")
  guard !station.is_empty() &&
    station.trim() == station[:] &&
    station.length() <= 16 else {
    fail("Invalid station.")
  }
  selection_windows(station, hourly(doc, true), detail)
}
