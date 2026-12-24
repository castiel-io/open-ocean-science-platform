///|
fn run() -> Unit raise {
  let args = @argparse.Command(
    "oxygen",
    about="One dissolved oxygen observation. Defaults demonstrate synthetic conditions.",
    options=[
      @argparse.OptionArg(
        "water",
        long="water",
        about="SP,zero-pressure potential temperature (C),density (kg/m^3). Default 35,15,1025.",
      ),
      @argparse.OptionArg(
        "level",
        long="level",
        about="SP,SA (g/kg),in-situ temperature (C),sea pressure (dbar). Replaces --water.",
      ),
      @argparse.OptionArg(
        "oxygen",
        long="oxygen",
        about="Measured O2 in --unit. Required with --water or --level.",
      ),
      @argparse.OptionArg("unit", long="unit", about="umol/kg or mg/L", default_values=[
        "umol/kg",
      ]),
      @argparse.OptionArg(
        "threshold",
        long="threshold",
        about="Flag concentrations strictly below this value in mg/L.",
        default_values=["2"],
      ),
    ],
  ).parse()
  let x = match args.values.get("oxygen") {
    Some([raw]) => @string.parse_double(raw)
    None | Some([]) if args.values.get("water") is (None | Some([])) &&
      args.values.get("level") is (None | Some([])) => 50.0
    _ => fail("missing oxygen")
  }
  let observation : @o2.Observation = match args.values["unit"][0] {
    "umol/kg" => MicromolesPerKg(x)
    "mg/L" => MilligramsPerLitre(x)
    _ => fail("unknown oxygen unit")
  }
  let threshold_mg_l = @string.parse_double(args.values["threshold"][0])
  let (sp, result) = match
    (args.values.get("water"), args.values.get("level")) {
    (None | Some([]), None | Some([])) =>
      (35.0, @o2.diagnose(35, 15, 1025, observation, threshold_mg_l~))
    (Some([raw]), None | Some([])) => {
      guard raw.split(",").to_array() is [s, t, r] else {
        fail("expected water")
      }
      let sp = @string.parse_double(s)
      (
        sp,
        @o2.diagnose(
          sp,
          @string.parse_double(t),
          @string.parse_double(r),
          observation,
          threshold_mg_l~,
        ),
      )
    }
    (None | Some([]), Some([raw])) => {
      guard raw.split(",").to_array() is [s, a, t, p] else {
        fail("expected level")
      }
      let sp = @string.parse_double(s)
      (
        sp,
        @o2.at_level(
          sp,
          @string.parse_double(a),
          @string.parse_double(t),
          @string.parse_double(p),
          observation,
          threshold_mg_l~,
        ),
      )
    }
    _ => fail("expected one source")
  }
  guard result is Some(r) else { fail("invalid observation") }
  let row : Json = {
    "kind": "oxygen",
    "sp": Json(sp),
    "pt0_c": Json(r.pt0_c),
    "density_kg_m3": Json(r.density_kg_m3),
    "equilibrium_umol_kg": Json(r.equilibrium_umol_kg),
    "oxygen_umol_kg": Json(r.oxygen_umol_kg),
    "oxygen_mg_l": Json(r.oxygen_mg_l),
    "saturation_pct": Json(r.saturation_pct),
    "aou_umol_kg": Json(r.aou_umol_kg),
    "threshold_mg_l": Json(r.threshold_mg_l),
    "hypoxic": Json(r.hypoxic),
  }
  println(row.stringify())
}

///|
fn main {
  run() catch {
    _ =>
      @cli.invalid(
        "Expected one water sample and valid oxygen, unit and threshold. See --help.",
      )
  }
}
