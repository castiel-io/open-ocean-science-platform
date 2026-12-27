///|
fn field(obj : Json, name : String) -> Json raise {
  guard obj is Object(fields) && fields.get(name) is Some(value) else {
    fail("Missing JSON field \{name}.")
  }
  value
}

///|
fn text_field(obj : Json, name : String) -> String raise {
  guard field(obj, name) is String(value) else {
    fail("Expected string field \{name}.")
  }
  value
}

///|
priv struct Hour {
  utc : String
  tick : Int32
  level : Double?
}

///|
/// Skip inferred, out-of-limit and blank observations. Never fill gaps.
/// The prediction window must be contiguous so it defines the holdout.
fn hourly(doc : Json, observed : Bool) -> Array[Hour] raise {
  let name = if observed { "data" } else { "predictions" }
  guard field(doc, name) is Array(rows) &&
    rows.length() > 0 &&
    rows.length() <= 100000 else {
    fail("Expected 1 to 100000 hourly records.")
  }
  let hours : Array[Hour] = []
  let mut last = -1
  for r in rows {
    let utc = text_field(r, "t")
    let tick = minute(utc) / 60
    guard utc[14:] == "00" &&
      tick > last &&
      (observed || last < 0 || tick == last + 1) else {
      fail("Expected ascending UTC hours and consecutive prediction times.")
    }
    last = tick
    let good = if observed {
      match text_field(r, "f") {
        "0,0" => true
        "1,0" | "0,1" | "1,1" => false
        _ => fail("Unexpected hourly height flags.")
      }
    } else {
      true
    }
    let raw = text_field(r, "v")
    let level = if !good || (observed && raw.is_empty()) {
      None
    } else {
      let x = decimal(raw[:])
      guard x.abs() < 100 else { fail("Expected water levels in metres.") }
      Some(x)
    }
    hours.push({ utc, tick, level, })
  }
  hours
}

///|
/// Observed minus predicted. Track only verified readings. A skipped
/// observation breaks the chain because the next UTC tick is not adjacent.
priv struct Residual {
  mut n : Int32
  mut mean : Double
  mut m2 : Double
  mut minimum : Double
  mut min_time : String
  mut maximum : Double
  mut max_time : String
  mut previous : Double
  mut tick : Int32
  mut utc : String
  mut pairs : Int32
  mut change : Double
  mut start : String
  mut end : String
}

///|
fn Residual::new() -> Residual {
  {
    n: 0,
    mean: 0,
    m2: 0,
    minimum: 0,
    min_time: "",
    maximum: 0,
    max_time: "",
    previous: 0,
    tick: 0,
    utc: "",
    pairs: 0,
    change: 0,
    start: "",
    end: "",
  }
}

///|
fn Residual::add(self : Residual, hour : Hour, value : Double) -> Unit {
  // Keep the first time on a tie, allowing for floating-point roundoff.
  let tol = 1.0e-12
  if self.n == 0 || value < self.minimum - tol {
    self.minimum = value
    self.min_time = hour.utc
  }
  if self.n == 0 || value > self.maximum + tol {
    self.maximum = value
    self.max_time = hour.utc
  }
  if self.n > 0 && hour.tick == self.tick + 1 {
    let change = value - self.previous
    if self.pairs == 0 || change.abs() > self.change.abs() + tol {
      self.change = change
      self.start = self.utc
      self.end = hour.utc
    }
    self.pairs += 1
  }
  self.previous = value
  self.tick = hour.tick
  self.utc = hour.utc
  self.n += 1
  let delta = value - self.mean
  self.mean += delta / self.n.to_double()
  self.m2 += delta * (value - self.mean)
}

///|
fn Residual::report(self : Residual) -> Json {
  guard self.n > 0 else { return Json::null() }
  {
    "mean_m": Json(self.mean),
    "std_m": Json((self.m2 / self.n.to_double()).sqrt()),
    "min_m": Json(self.minimum),
    "min_utc": Json(self.min_time),
    "max_m": Json(self.maximum),
    "max_utc": Json(self.max_time),
    "hourly_pairs": Json(self.pairs),
    "max_hourly_change": if self.pairs == 0 {
      Json::null()
    } else {
      {
        "from_utc": Json(self.start),
        "to_utc": Json(self.end),
        "change_m": Json(self.change),
      }
    },
  }
}

///|
/// Both products must have been requested for the same station, datum,
/// GMT and metric units. The prediction JSON does not carry this metadata.
/// Only observations strictly before the prediction window enter the fit.
fn tide_records(
  observed : String,
  forecast : String,
  detail : Bool,
) -> Array[Json] raise {
  let obs = parse_bounded(observed)
  let station = text_field(field(obs, "metadata"), "id")
  guard !station.trim().is_empty() && station.length() <= 16 else {
    fail("Invalid station ID.")
  }
  let a = hourly(obs, true)
  let b = hourly(parse_bounded(forecast), false)
  let train : Array[@tides.Sample] = []
  let hold : Array[@tides.Sample] = []
  let verified : Map[Int32, Double] = Map([])
  let start = b[0].tick
  let stop = b[b.length() - 1].tick
  let zero = a[0].tick
  guard zero < start && a[a.length() - 1].tick >= stop else {
    fail("Observations must cover training and the prediction window.")
  }
  let mut skipped = 0
  for row in a {
    if row.tick > stop {
      break
    }
    guard row.level is Some(level_m) else {
      if row.tick < start {
        skipped += 1
      }
      continue
    }
    let hours = (row.tick - zero).to_double()
    if row.tick < start {
      train.push({ hours, level_m, })
    } else {
      hold.push({ hours, level_m, })
      verified[row.tick] = level_m
    }
  }
  guard @tides.fit(train) is Some(model) else {
    fail("Need a well-conditioned tide fit spanning at least 28 days.")
  }
  guard @tides.evaluate(model, hold) is Some(errors) else {
    fail("No usable hourly validation window.")
  }
  let out = [Json::null()]
  let mut bias = 0.0
  let mut mae = 0.0
  let mut mse = 0.0
  let mut peak = 0.0
  let official_residual = Residual::new()
  let model_residual = Residual::new()
  for row in b {
    guard row.level is Some(official) &&
      @tides.predict(model, (row.tick - zero).to_double()) is Some(fitted) else {
      fail("Invalid prediction.")
    }
    let level = verified.get(row.tick)
    if level is Some(x) {
      official_residual.add(row, x - official)
      model_residual.add(row, x - fitted)
      let e = official - x
      bias += e
      mae += e.abs()
      mse += e * e
      if e.abs() > peak {
        peak = e.abs()
      }
    }
    if detail {
      out.push({
        "kind": "tide",
        "utc": Json(row.utc),
        "observed_m": number(level),
        "model_m": Json(fitted),
        "official_m": Json(official),
        "official_residual_m": number(level.map(x => x - official)),
        "model_residual_m": number(level.map(x => x - fitted)),
      })
    }
  }
  let n = errors.count.to_double()
  out[0] = {
    "kind": "tides",
    "station": Json(station),
    "epoch_utc": Json(a[0].utc),
    "start_utc": Json(b[0].utc),
    "end_utc": Json(b[b.length() - 1].utc),
    "training": Json(train.length()),
    "excluded_training": Json(skipped),
    "predictions": Json(b.length()),
    "evaluated": Json(errors.count),
    "residual": {
      "valid_hours": Json(errors.count),
      "missing_hours": Json(b.length() - errors.count),
      "official": official_residual.report(),
      "model": model_residual.report(),
    },
    "model": {
      "bias_m": Json(errors.bias_m),
      "mae_m": Json(errors.mae_m),
      "rmse_m": Json(errors.rmse_m),
      "max_abs_m": Json(errors.max_abs_m),
    },
    "official": {
      "bias_m": Json(bias / n),
      "mae_m": Json(mae / n),
      "rmse_m": Json((mse / n).sqrt()),
      "max_abs_m": Json(peak),
    },
  }
  out
}

///|
/// RC3 deprecates the depth label without a replacement. Keep the tighter
/// input limit here instead of accepting the parser default of 128.
#warnings("-deprecated")
fn parse_bounded(text : String) -> Json raise {
  @json.parse(text, reject_duplicate_keys=true, max_nesting_depth=8)
}
