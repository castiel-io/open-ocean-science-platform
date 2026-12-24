///|
fn pair(p : @currents.Position) -> Json {
  Json([p.lon, p.lat])
}

///|
fn report_oil(
  field : @currents.Field,
  source : @model.Release,
  params : Array[Double],
) -> Json raise {
  guard params
    is [mass_kg, east_m_s, north_m_s, windage, evaporation_h, entrainment_h] else {
    fail("Expected mass, wind components, windage and two rates.")
  }
  let result = @model.oil(field, source, {
    mass_kg,
    wind: { east_m_s, north_m_s, },
    windage,
    evaporation_h,
    entrainment_h,
  })
  let samples : Array[Json] = []
  for i, b in result.budgets {
    samples.push({
      "elapsed_s": Json(i.to_double() * source.run.dt_s),
      "lon_lat": pair(result.track.points[i]),
      "surface_kg": Json(b.surface_kg),
      "evaporated_kg": Json(b.evaporated_kg),
      "entrained_kg": Json(b.entrained_kg),
    })
  }
  { "status": Json(result.track.status), "samples": Json::array(samples) }
}

///|
fn report_cloud(
  field : @currents.Field,
  source : @model.Release,
  params : Array[Double],
) -> Json raise {
  guard params is [n, start_sd_m, bias_sd_m_s] &&
    n >= 2 &&
    n <= 4096 &&
    n.floor() == n else {
    fail("Expected count, release and velocity uncertainties.")
  }
  let result = @model.ensemble(field, source, {
    members: n.to_int(),
    start_sd_m,
    bias_sd_m_s,
  })
  let rows : Array[Json] = []
  for m in result.members {
    rows.push({
      "seed": Json(m.seed),
      "status": Json(m.status),
      "elapsed_s": Json(m.elapsed_s),
      "start": pair(m.start),
      "endpoint": pair(m.endpoint),
      "bias_m_s": Json([m.bias.east_m_s, m.bias.north_m_s]),
    })
  }
  let spread : Json = match result.spread {
    Some(s) =>
      {
        "center": pair(s.center),
        "r50_m": Json(s.r50_m),
        "r90_m": Json(s.r90_m),
        "rms_m": Json(s.rms_m),
      }
    None => Json::null()
  }
  {
    "complete": Json(result.complete),
    "no_data": Json(result.no_data),
    "step_limit": Json(result.step_limit),
    "spread": spread,
    "members": Json::array(rows),
  }
}

///|
fn report_plastic(
  field : @currents.Field,
  source : @model.Release,
  params : Array[Double],
) -> Json raise {
  guard params
    is [
      diameter_um,
      density,
      water_density,
      viscosity_pa_s,
      initial_m,
      bottom_m,
    ] else {
    fail("Expected sphere and water column.")
  }
  let result = @model.plastic(
    field,
    source,
    { diameter_um, density, water_density, viscosity_pa_s, },
    initial_m,
    bottom_m,
  )
  let samples : Array[Json] = []
  for i, z in result.depths_m {
    samples.push({
      "elapsed_s": Json(i.to_double() * result.dt_s),
      "lon_lat": pair(result.track.points[i]),
      "depth_m": Json(z),
    })
  }
  {
    "status": Json(result.track.status),
    "deposited": Json(result.deposited),
    "actual_dt_s": Json(result.dt_s),
    "down_m_s": Json(result.settling.down_m_s),
    "reynolds": Json(result.settling.reynolds),
    "samples": Json::array(samples),
  }
}

///|
fn run() -> Unit raise {
  let args = @argparse.Command(
    "drift",
    about="Hypothetical teaching scenarios only. Never use for emergency decisions.",
    options=[
      @argparse.OptionArg(
        "kind",
        long="kind",
        about="oil, ensemble or plastic.",
        default_values=["oil"],
      ),
      @argparse.OptionArg(
        "params",
        long="params",
        about="Comma-separated parameters for the selected scenario. See docs/drift.md.",
      ),
      @argparse.OptionArg(
        "grid",
        long="grid",
        about="Optional inline JSON grid as in cmd/currents.",
      ),
      @argparse.OptionArg(
        "lon",
        long="lon",
        about="Initial longitude, degrees east.",
        default_values=["179.99"],
      ),
      @argparse.OptionArg(
        "lat",
        long="lat",
        about="Initial latitude, degrees north.",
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
      @argparse.OptionArg("steps", long="steps", about="Number of steps.", default_values=[
        "24",
      ]),
      @argparse.OptionArg(
        "diffusion",
        long="diffusion",
        about="Diffusivity in square metres per second.",
        default_values=["2"],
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
    None | Some([]) => (@currents.example(), true)
    Some([text]) => (@currents.parse_grid(text), false)
    _ => fail("Expected one grid.")
  }
  let source : @model.Release = {
    start: {
      lon: @string.parse_double(arg("lon")),
      lat: @string.parse_double(arg("lat")),
    },
    time_s: @string.parse_double(arg("time")),
    run: {
      dt_s: @string.parse_double(arg("dt")),
      steps: @string.parse_int(arg("steps")),
      diffusivity_m2_s: @string.parse_double(arg("diffusion")),
      seed: @string.parse_int(arg("seed")),
    },
  }
  let kind = arg("kind")
  let params : Array[Double] = match args.values.get("params") {
    None | Some([]) =>
      match kind {
        "oil" => [1000, 5, 2, 0.03, 0.04, 0.01]
        "ensemble" => [32, 100, 0.1]
        "plastic" => [50, 1200, 1025, 0.001, 1, 4]
        _ => fail("Unknown scenario.")
      }
    Some([text]) => {
      guard text.length() <= 512 else { fail("Too many parameters.") }
      let list = []
      for value in text.split(",") {
        list.push(@string.parse_double(value))
      }
      list
    }
    _ => fail("Expected a single parameter list.")
  }
  let result = match kind {
    "oil" => report_oil(field, source, params)
    "ensemble" => report_cloud(field, source, params)
    "plastic" => report_plastic(field, source, params)
    _ => fail("Unknown scenario.")
  }
  let out : Json = {
    "kind": Json(kind),
    "teaching_only": true,
    "synthetic_grid": Json(synthetic),
    "start": pair(source.start),
    "time_s": Json(source.time_s),
    "steps": Json(source.run.steps),
    "dt_s": Json(source.run.dt_s),
    "diffusivity_m2_s": Json(source.run.diffusivity_m2_s),
    "seed": Json(source.run.seed),
    "params": Json(params),
    "result": result,
  }
  println(out.stringify())
}

///|
fn main {
  run() catch {
    _ =>
      @cli.invalid(
        "Invalid teaching scenario or physical limits exceeded. See --help and docs/drift.md.",
      )
  }
}
