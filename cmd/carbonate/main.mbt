///|
fn state(s : @chem.Equilibrium) -> Json {
  {
    "dic_umol_kg": Json(s.dic_umol_kg),
    "ph_total": Json(s.ph_total),
    "co2_star_umol_kg": Json(s.co2_star_umol_kg),
    "bicarbonate_umol_kg": Json(s.bicarbonate_umol_kg),
    "carbonate_umol_kg": Json(s.carbonate_umol_kg),
    "fco2_uatm": Json(s.fco2_uatm),
    "pco2_uatm": Json(s.pco2_uatm),
    "omega_aragonite": Json(s.omega_aragonite),
    "alkalinity_residual_umol_kg": Json(s.alkalinity_residual_umol_kg),
  }
}

///|
fn run() -> Unit raise {
  let args = @argparse.Command(
    "carbonate",
    about="Surface total-scale carbonate equilibrium and an added CO2 scenario. Defaults are synthetic.",
    options=[
      @argparse.OptionArg(
        "sp",
        long="sp",
        about="Practical Salinity (20..40)",
        default_values=["35"],
      ),
      @argparse.OptionArg("temp", long="temp", about="Temperature (9..33 C)", default_values=[
        "25",
      ]),
      @argparse.OptionArg(
        "ta",
        long="ta",
        about="Total alkalinity in umol/kg",
        default_values=["2300"],
      ),
      @argparse.OptionArg(
        "dic",
        long="dic",
        about="Initial dissolved inorganic carbon in umol/kg",
        default_values=["2000"],
      ),
      @argparse.OptionArg(
        "add",
        long="add",
        about="CO2 added in umol/kg (0..500)",
        default_values=["100"],
      ),
    ],
  ).parse()
  fn number(key : String) -> Double raise {
    guard args.values.get(key) is Some([text]) else {
      fail("expected one number")
    }
    @string.parse_double(text)
  }
  let sp = number("sp")
  let temp = number("temp")
  let ta = number("ta")
  let added = number("add")
  guard @chem.add_carbon(sp, temp, ta, number("dic"), added) is Some(v) else {
    fail("invalid scenario")
  }
  let row : Json = {
    "kind": "carbonate",
    "sp": Json(sp),
    "temp_c": Json(temp),
    "ta_umol_kg": Json(ta),
    "added_umol_kg": Json(added),
    "before": state(v.before),
    "after": state(v.after),
    "delta_ph": Json(v.delta_ph),
    "hydrogen_change_pct": Json(v.hydrogen_change_pct),
    "delta_pco2_uatm": Json(v.delta_pco2_uatm),
    "delta_carbonate_umol_kg": Json(v.delta_carbonate_umol_kg),
    "delta_omega_aragonite": Json(v.delta_omega_aragonite),
  }
  println(row.stringify())
}

///|
fn main {
  run() catch {
    _ =>
      @cli.invalid(
        "Expected two valid surface equilibria with total pH 7..9 and pCO2 up to 10000 uatm. See --help.",
      )
  }
}
