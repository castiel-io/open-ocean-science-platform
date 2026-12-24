///|
fn option(value : Array[String]?) -> String raise {
  match value {
    None | Some([]) => ""
    Some([x]) if !x.is_empty() => x
    _ => raise @pipeline.Invalid("Expected one nonempty value per option.")
  }
}

///|
fn run() -> Unit raise {
  let args = @argparse.Command(
    "hydro",
    about="Compare column heat and mixed layer depth. Optionally compute relative geostrophic velocity.",
    options=[
      @argparse.OptionArg(
        "atlas",
        long="atlas",
        about="GSW-C directory (required)",
      ),
      @argparse.OptionArg(
        "window",
        long="window",
        about="top_m,bottom_m,reference_m,threshold_kg_m3 (default 10,700,10,0.03)",
      ),
      @argparse.OptionArg(
        "section",
        long="section",
        about="Section along 2..32 ordered files. Supply 1..64 increasing depths in metres.",
      ),
      @argparse.OptionArg(
        "between",
        long="between",
        about="Interpolate a section. Specify field,max_km,fractions, e.g. ct,200,0.25,0.5,0.75. Requires --sigma.",
      ),
      @argparse.OptionArg(
        "sigma",
        long="sigma",
        about="One nonnegative standard uncertainty per file at section depths, in the units of --between. Assumes uncorrelated stations.",
      ),
      @argparse.OptionArg(
        "front",
        long="front",
        about="Screen adjacent stations at section depths, e.g. ct,0.005. Absolute threshold per km for ct, sa, rho or sigma0.",
      ),
      @argparse.OptionArg(
        "objective",
        long="objective",
        about="field,background,signal_sd,observation_sd,length_km,radius_km. Use ct, sa or sigma0 at --section depths.",
      ),
      @argparse.OptionArg(
        "domain",
        long="domain",
        about="west,south,east,north,nx,ny for --objective. West > east crosses the dateline.",
      ),
      @argparse.OptionArg(
        "mixing",
        long="mixing",
        about="Three water types in the form SA1,CT1,SA2,CT2,SA3,CT3 (g/kg and degrees C).",
      ),
      @argparse.OptionArg(
        "wavelength",
        long="wavelength",
        about="1..16 increasing horizontal wavelengths in km for --modes.",
      ),
      @argparse.OptionArg(
        "modes",
        long="modes",
        about="Internal waves in a stably stratified slab. Supply top_m,bottom_m and 1..8 hydrostatic modes.",
      ),
      @argparse.OptionArg(
        "transport",
        long="transport",
        about="Reference pressure and 2..64 increasing bounds in dbar for relative transport in Sv. Positive left of file order.",
      ),
      @argparse.OptionArg(
        "flow",
        long="flow",
        about="Reference pressure and 1..64 targets in dbar. Two stations within 24 hours, positive left of file order.",
      ),
    ],
    positionals=[
      @argparse.PositionArg(
        "files",
        num_args=@argparse.ValueRange(lower=1, upper=32),
        about="Local Argo core casts",
      ),
    ],
  ).parse()
  guard args.values.get("files") is Some(paths) else {
    raise @pipeline.Invalid("Expected Argo files.")
  }
  let window = option(args.values.get("window"))
  let section = option(args.values.get("section"))
  let between = option(args.values.get("between"))
  let sigma = option(args.values.get("sigma"))
  let front = option(args.values.get("front"))
  let objective = option(args.values.get("objective"))
  let domain = option(args.values.get("domain"))
  let mixing = option(args.values.get("mixing"))
  let wavelength = option(args.values.get("wavelength"))
  let modes = option(args.values.get("modes"))
  let transport = option(args.values.get("transport"))
  let flow = option(args.values.get("flow"))
  let atlas = @localatlas.read_atlas(option(args.values.get("atlas")))
  let files = []
  let mut remaining = 67108864
  for p in paths {
    let data = @localfile.read_file(p, limit=remaining.min(16777216))
    guard data.length() > 0 else {
      raise @pipeline.Invalid(
        "Cannot read input. Expected 16 MiB per file and 64 MiB per batch at most.",
      )
    }
    remaining -= data.length()
    files.push(data)
  }
  let result = @water.run(
    files,
    atlas,
    window,
    flow,
    section~,
    front~,
    between~,
    sigma~,
    transport~,
    modes~,
    wavelength~,
    mixing~,
    objective~,
    domain~,
  )
  for row in result {
    println(row.stringify())
  }
}

///|
fn main {
  run() catch {
    @pipeline.Invalid(message) => @localfile.diagnostic(message)
    _ => @localfile.diagnostic("Invalid hydrographic arguments. See --help.")
  }
}
