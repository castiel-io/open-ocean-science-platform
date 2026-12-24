///|
/// The 0.10 Hz and 0.20 Hz bands are 0.01 Hz wide. Split a fixed
/// variance between them to isolate the effect of group velocity.
fn run() -> Unit raise {
  let args = @argparse.Command(
    "offshore",
    about="Synthetic offshore resource comparison",
    options=[
      @argparse.OptionArg(
        "wind",
        long="wind",
        about="Wind speed at measurement height (m/s)",
        default_values=["10"],
      ),
      @argparse.OptionArg(
        "depth",
        long="depth",
        about="Water depth (20 to 12000 m)",
        default_values=["50"],
      ),
      @argparse.OptionArg(
        "share",
        long="share",
        about="Variance share in the 10 s band (0 to 1)",
        default_values=["0.75"],
      ),
    ],
  ).parse()
  fn value(k : String) -> Double raise {
    guard args.values.get(k) is Some([raw]) else { fail("value") }
    @string.parse_double(raw)
  }
  let wind = value("wind")
  let depth = value("depth")
  let share = value("share")
  guard share >= 0 &&
    share <= 1 &&
    depth >= 20 &&
    depth <= 12000 &&
    @series.wind_density(wind) is Some(watts) else {
    fail("parameters")
  }
  let spectrum : Array[Double?] = Array::make(47, Some(0))
  spectrum[14] = Some(25 * share)
  spectrum[24] = Some(25 * (1 - share))
  guard @series.wave_power(spectrum) is Some(deep) &&
    @series.wave_power(spectrum, depth_m=depth) is Some(finite) else {
    fail("spectrum")
  }
  let record : Json = {
    "synthetic": true,
    "wind_m_s": Json(wind),
    "wind_w_m2": Json(watts),
    "hm0_m": 2,
    "share_10s": Json(share),
    "depth_m": Json(depth),
    "wave_deep_w_m": Json(deep),
    "wave_local_w_m": Json(finite),
  }
  println(record.stringify())
}

///|
fn main {
  run() catch {
    _ =>
      @cli.invalid(
        "Expected --wind in [0,99), --depth in [20,12000], --share in [0,1].",
      )
  }
}
