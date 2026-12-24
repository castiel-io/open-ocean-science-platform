///|
fn run() -> Unit raise {
  let args = @argparse.Command(
    "currents",
    about="Sample currents and integrate particles. Synthetic field unless a compact grid is supplied.",
    options=[
      @argparse.OptionArg(
        "grid",
        long="grid",
        about="Current grid as inline JSON.",
      ),
      @argparse.OptionArg(
        "lon",
        long="lon",
        about="Starting longitude in degrees east.",
        default_values=["179.99"],
      ),
      @argparse.OptionArg(
        "lat",
        long="lat",
        about="Starting latitude in degrees north.",
        default_values=["0"],
      ),
      @argparse.OptionArg(
        "time",
        long="time",
        about="Initial time in grid seconds.",
        default_values=["0"],
      ),
      @argparse.OptionArg("dt", long="dt", about="Step in seconds.", default_values=[
        "600",
      ]),
      @argparse.OptionArg(
        "steps",
        long="steps",
        about="Step count (0 samples the current only).",
        default_values=["6"],
      ),
      @argparse.OptionArg(
        "diffusion",
        long="diffusion",
        about="Uniform diffusivity in square metres per second.",
        default_values=["0"],
      ),
      @argparse.OptionArg(
        "particles",
        long="particles",
        about="Number of particles starting at the same point.",
        default_values=["1"],
      ),
      @argparse.OptionArg("seed", long="seed", about="First random seed.", default_values=[
        "42",
      ]),
    ],
  ).parse()
  fn arg(name : String) -> String raise {
    guard args.values.get(name) is Some([value]) else {
      fail("Expected one value.")
    }
    value
  }
  let (field, synthetic) = match args.values.get("grid") {
    None | Some([]) => (@flow.example(), true)
    Some([text]) => (@flow.parse_grid(text), false)
    _ => fail("Expected one grid.")
  }
  let time = @string.parse_double(arg("time"))
  let start : @flow.Position = {
    lon: @string.parse_double(arg("lon")),
    lat: @string.parse_double(arg("lat")),
  }
  let n = @string.parse_int(arg("particles"))
  let settings : @flow.Run = {
    dt_s: @string.parse_double(arg("dt")),
    steps: @string.parse_int(arg("steps")),
    diffusivity_m2_s: @string.parse_double(arg("diffusion")),
    seed: @string.parse_int(arg("seed")),
  }
  guard settings.valid() &&
    n >= 1 &&
    n <= 4096 &&
    settings.steps <= 262144 / n &&
    settings.seed <= 2147483647 - (n - 1) else {
    fail("Invalid work budget.")
  }
  let first = field.trace(start, time, settings)
  let velocity : Json = match field.sample(start.lon, start.lat, time) {
    None => Json::null()
    Some(v) => Json([v.east_m_s, v.north_m_s])
  }
  let header : Json = {
    "kind": "current",
    "synthetic": Json(synthetic),
    "velocity_m_s": velocity,
    "time_s": Json(time),
    "dt_s": Json(settings.dt_s),
    "steps": Json(settings.steps),
    "diffusivity_m2_s": Json(settings.diffusivity_m2_s),
    "particles": Json(n),
  }
  println(header.stringify())
  for i in 0..<n {
    let seed = settings.seed + i
    let track = if i == 0 {
      first
    } else {
      field.trace(start, time, { ..settings, seed, })
    }
    let row : Json = {
      "kind": "particle",
      "id": Json(i),
      "seed": Json(seed),
      "status": Json(track.status),
      "elapsed_s": Json(track.elapsed_s),
      "lon_lat": Json::array(track.points.map(p => Json([p.lon, p.lat]))),
    }
    println(row.stringify())
  }
}

///|
fn main {
  run() catch {
    _ =>
      @cli.invalid(
        "Invalid current grid, coordinates or integration settings. See --help.",
      )
  }
}
