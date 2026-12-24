// Synthetic semidiurnal and diurnal tides, plus an optional independent
// 73-hour oscillation outside the model's set of constituents.

///|
fn series(hour : Int32, residual : Double) -> @tide.Sample {
  let h = hour.to_double()
  let rad = h * 3.141592653589793 / 180.0
  let level_m = 1.5 +
    0.9 * @math.cos(rad * 28.984104) +
    0.2 * @math.sin(rad * 30.0) +
    0.12 * @math.cos(rad * 15.041069) +
    residual * @math.sin(rad * 360.0 / 73.0)
  { hours: h, level_m, }
}

///|
fn run() -> Unit raise {
  let args = @argparse.Command("tides", options=[
    @argparse.OptionArg(
      "hours",
      long="hours",
      about="Hold out the next 1 to 168 hourly samples",
      default_values=["24"],
    ),
    @argparse.OptionArg(
      "residual",
      long="residual",
      about="Amplitude of the extra 73-hour oscillation in metres (0 to 1)",
      default_values=["0.08"],
    ),
  ]).parse()
  let n = @string.parse_int(args.values["hours"][0])
  let residual = @string.parse_double(args.values["residual"][0])
  guard n > 0 && n <= 168 && residual >= 0.0 && residual <= 1.0 else {
    fail("invalid options")
  }
  let train = Array::makei(1440, fn(i) { series(i, residual) })
  let holdout = Array::makei(n, fn(i) { series(1440 + i, residual) })
  guard @tide.fit(train) is Some(model) else { fail("fit failed") }
  guard @tide.evaluate(model, holdout) is Some(err) else {
    fail("evaluation failed")
  }
  println(
    "kind,elapsed_hours,synthetic_m,prediction_m,error_m,count,bias_m,mae_m,rmse_m,max_abs_m",
  )
  for p in holdout {
    guard @tide.predict(model, p.hours) is Some(y) else {
      fail("invalid prediction")
    }
    println("sample,\{p.hours},\{p.level_m},\{y},\{y-p.level_m},,,,,")
  }

  println(
    "summary,,,,,\{err.count},\{err.bias_m},\{err.mae_m},\{err.rmse_m},\{err.max_abs_m}",
  )
}

///|
fn main {
  run() catch {
    _ =>
      @cli.invalid(
        "Usage: moon run cmd/tides -- --hours 24 --residual 0.08 (1 to 168 hours, 0 to 1 m, synthetic data only)",
      )
  }
}
