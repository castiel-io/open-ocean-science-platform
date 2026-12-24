///|
fn run() -> Unit raise {
  let args = @argparse.Command("coastal", options=[
    @argparse.OptionArg(
      "profile",
      long="profile",
      about="Distance/depth pairs in metres, from zero",
      allow_hyphen_values=true,
      default_values=["0/4000,300000/2000,400000/200,450000/30"],
    ),
    @argparse.OptionArg(
      "pressure",
      long="pressure",
      about="Uniform pressure in hPa",
      allow_hyphen_values=true,
      default_values=["979.8"],
    ),
    @argparse.OptionArg(
      "reference",
      long="reference",
      about="Reference pressure in hPa",
      allow_hyphen_values=true,
      default_values=["1013.25"],
    ),
    @argparse.OptionArg(
      "wind",
      long="wind",
      about="Signed along-path wind in m/s",
      allow_hyphen_values=true,
      default_values=["12.1"],
    ),
    @argparse.OptionArg(
      "drag",
      long="drag",
      about="Constant air-sea drag coefficient",
      allow_hyphen_values=true,
      default_values=["0.0015"],
    ),
    @argparse.OptionArg(
      "mode",
      long="mode",
      about="wave, setup or both",
      allow_hyphen_values=true,
      default_values=["both"],
    ),
  ]).parse()
  let profile = args.values["profile"][0]
  let pressure = @string.parse_double(args.values["pressure"][0])
  let reference = @string.parse_double(args.values["reference"][0])
  let wind = @string.parse_double(args.values["wind"][0])
  let drag = @string.parse_double(args.values["drag"][0])
  let mode = args.values["mode"][0]
  let line : Array[@model.Station] = []
  for item in profile.split(",") {
    guard item.split("/").collect() is [distance, depth] else {
      fail("profile")
    }
    line.push({
      distance_m: @string.parse_double(distance),
      depth_m: @string.parse_double(depth),
    })
  }
  guard @model.tsunami_travel(line) is Some(wave) else { fail("water path") }
  let result = if mode == "wave" {
    None
  } else {
    guard @model.surge_setup(line, pressure, reference, wind, drag)
      is Some(setup) else {
      fail("linear limit")
    }
    Some(setup)
  }
  guard mode == "both" || mode == "wave" || mode == "setup" else {
    fail("mode")
  }
  if mode != "setup" {
    println("educational_1d,distance_m,depth_m,speed_m_s,elapsed_s")
    for i, v in wave {
      println(
        "long_wave,\{line[i].distance_m},\{line[i].depth_m},\{v.speed_m_s},\{v.elapsed_s}",
      )
    }
  }
  if result is Some(setup) {
    println("pressure_m,wind_m,static_setup_m")
    println("\{setup.pressure_m},\{setup.wind_m},\{setup.total_m}")
  }
}

///|
fn main {
  run() catch {
    _ =>
      @cli.invalid(
        "Check --profile=0/100,50000/30 and forcing values. Educational model only, no alerts.",
      )
  }
}
