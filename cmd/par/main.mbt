///|
fn run() -> Unit raise {
  let args = @argparse.Command(
    "par",
    about="Analyse delayed-mode S-profile PAR and optional chlorophyll (CDF-1 or CDF-2).",
    options=[
      @argparse.OptionArg(
        "fit",
        long="fit",
        about="Upper fitting window (5–20 m)",
        default_values=["10"],
      ),
      @argparse.OptionArg(
        "gap",
        long="gap",
        about="Maximum connected interval (0–20 m, exclusive of zero)",
        default_values=["5"],
      ),
    ],
    positionals=[@argparse.PositionArg("file", about="Local SD profile file")],
  ).parse()
  guard args.values.get("file") is Some([path]) else {
    fail("Expected one local S-profile file.")
  }
  let p = @argo.read_radiometry(@localfile.read_file(path))
  let chla = match p.chla {
    Some(c) => c.samples
    None => []
  }
  let analysis = par_report(
    p.par.samples,
    chla,
    p.lat,
    @string.parse_double(args.values["fit"][0]),
    @string.parse_double(args.values["gap"][0]),
  )
  guard analysis is Object(_) else { fail("Invalid depth, fit window or gap.") }
  let result : Json = { "source": p.report(), "analysis": analysis }
  println(result.stringify())
}

///|
fn main {
  run() catch {
    Failure(s) => @localfile.diagnostic(s)
    _ => @localfile.diagnostic("Invalid input or arguments. See --help.")
  }
}
