///|
fn run() -> Unit raise {
  let cmd = @argparse.Command("waves", options=[
    @argparse.OptionArg(
      "period",
      long="period",
      about="Wave period in seconds",
      default_values=["10"],
    ),
    @argparse.OptionArg(
      "height",
      long="height",
      about="Initial wave height in metres at 200 m depth",
      default_values=["0.1"],
    ),
  ])
  let args = cmd.parse()
  let period = @string.parse_double(args.values["period"][0])
  let height = @string.parse_double(args.values["height"][0])
  guard @wave.solve(period, 200.0, height) is Some(_) else {
    fail("invalid initial wave")
  }
  println("depth_m,height_m,wavelength_m,phase_m_s,group_m_s,flux_W_m")
  for d in [200.0, 100.0, 50.0, 20.0, 10.0, 5.0, 2.0] {
    guard @wave.shoal(period, height, 200.0, d) is Some(h) else {
      println("\{d},NA,NA,NA,NA,NA")
      continue
    }
    guard @wave.solve(period, d, h) is Some(w) else {
      fail("invalid local wave")
    }
    println(
      "\{d},\{h},\{w.wavelength_m},\{w.phase_m_s},\{w.group_m_s},\{w.flux_w_m}",
    )
  }
}

///|
fn main {
  run() catch {
    _ =>
      @cli.invalid(
        "Usage: moon run cmd/waves -- --period 10 --height 0.1  (seconds and metres, small regular waves only)",
      )
  }
}
