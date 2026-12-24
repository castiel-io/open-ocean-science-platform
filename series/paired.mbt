///|
priv struct PairedErrors {
  mut count : Int32
  mut base : Double
  mut extended : Double
}

///|
fn PairedErrors::empty() -> PairedErrors {
  { count: 0, base: 0.0, extended: 0.0, }
}

///|
fn PairedErrors::add(
  self : PairedErrors,
  original : Double,
  extended : Double,
) -> Unit {
  self.count += 1
  self.base += original * original
  self.extended += extended * extended
}

///|
fn PairedErrors::report(self : PairedErrors) -> Json {
  let n = self.count.to_double()
  let a = if self.count > 0 { Some((self.base / n).sqrt()) } else { None }
  let b = if self.count > 0 { Some((self.extended / n).sqrt()) } else { None }
  { "hours": Json(self.count), "rmse7_m": number(a), "rmse12_m": number(b) }
}

///|
/// Compare on common hours only. Descriptive amplitudes are fitted separately
/// over the full input, never used to forecast any validation week.
fn compare_terms(text : String, detail : Bool) -> Array[Json] raise {
  let doc = @json.parse(text, reject_duplicate_keys=true, max_nesting_depth=8)
  let station = text_field(field(doc, "metadata"), "id")
  guard !station.is_empty() &&
    station.trim() == station[:] &&
    station.length() <= 16 else {
    fail("Invalid station.")
  }
  let rows = hourly(doc, true)
  let out = [Json::null()]
  let total = PairedErrors::empty()
  let months = Array::makei(12, fn(_) { PairedErrors::empty() })
  let mut fitted = 0
  let mut scored = 0
  let (weeks, tail) = validation_windows(rows, fn(i, train, hold, indices) {
    let week = PairedErrors::empty()
    let models = (@tides.fit(train), @tides.fit_extended(train))
    if models is (Some(a), Some(b)) {
      fitted += 1
      for j, s in hold {
        guard @tides.predict(a, s.hours) is Some(x) &&
          @tides.predict(b, s.hours) is Some(y) else {
          continue
        }
        let utc = rows[indices[j]].utc
        let month = (utc[5].to_int() - 48) * 10 + utc[6].to_int() - 48
        week.add(x - s.level_m, y - s.level_m)
        months[month - 1].add(x - s.level_m, y - s.level_m)
        total.add(x - s.level_m, y - s.level_m)
      }
    }
    if week.count > 0 {
      scored += 1
    }
    if detail {
      out.push({
        "kind": "term_week",
        "test_offset_hours": Json(i * 168 + 768),
        "training": Json(train.length()),
        "holdout": Json(hold.length()),
        "fit7": Json(models.0 is Some(_)),
        "fit12": Json(models.1 is Some(_)),
        "paired": week.report(),
      })
    }
  })
  let all : Array[@tides.Sample] = []
  for r in rows {
    if r.level is Some(level_m) {
      all.push({ hours: (r.tick - rows[0].tick).to_double(), level_m, })
    }
  }
  let amplitudes = match @tides.fit_extended(all) {
    None => Json::null()
    Some(m) =>
      Json::array(
        m
        .amplitudes()
        .map(fn(pair) { { "term": Json(pair.0), "amplitude_m": Json(pair.1) } }),
      )
  }
  let calendar : Array[Json] = []
  for i, m in months {
    calendar.push({ "month": Json(i + 1), "paired": m.report() })
  }
  out[0] = {
    "kind": "constituents",
    "station": Json(station),
    "epoch_utc": Json(rows[0].utc),
    "weeks": Json(weeks),
    "paired_fits": Json(fitted),
    "scored_weeks": Json(scored),
    "tail_hours": Json(tail),
    "paired": total.report(),
    "months": Json::array(calendar),
    "full_fit": amplitudes,
  }
  out
}
