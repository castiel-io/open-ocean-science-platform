///|
/// Read at most the measured size of a regular file. Reject short reads,
/// empty files, directories and inputs over the CDF reader's size limit.
extern "js" fn read_file(path : String) -> Bytes =
  #| path => {
  #|   const empty = new Uint8Array();
  #|   let fd, fs;
  #|   try {
  #|     fs = process.getBuiltinModule("fs");
  #|     fd = fs.openSync(path, fs.constants.O_RDONLY | fs.constants.O_NONBLOCK);
  #|     const stat = fs.fstatSync(fd);
  #|     if (!stat.isFile() || !stat.size || stat.size > 16777216) return empty;
  #|     const data = new Uint8Array(stat.size);
  #|     let pos = 0;
  #|     while (pos < data.length) {
  #|       const n = fs.readSync(fd, data, pos, data.length - pos, null);
  #|       if (!n) return empty;
  #|       pos += n;
  #|     }
  #|     return fs.fstatSync(fd).size === data.length ? data : empty;
  #|   } catch {
  #|     return empty;
  #|   } finally {
  #|     if (fd !== undefined) fs.closeSync(fd);
  #|   }
  #| }

///|
extern "js" fn diagnostic(message : String) -> Unit =
  #| message => { process.stderr.write(message + "\n"); process.exitCode = 2; }

///|
fn run() -> Unit raise {
  let args = @argparse.Command(
    "argo",
    about="Read local Argo 3.1 CDF-1 profiles and emit JSON Lines.",
    flags=[
      @argparse.FlagArg(
        "science",
        long="science",
        about="Include acoustic paths and stratification (requires --atlas)",
      ),
      @argparse.FlagArg(
        "compare",
        long="compare",
        about="Compare primary cycles of each float and direction (requires --atlas)",
      ),
      @argparse.FlagArg(
        "levels",
        long="levels",
        about="Include accepted and rejected levels",
      ),
    ],
    options=[
      @argparse.OptionArg(
        "bearing",
        long="bearing",
        about="Project profile and rays on a sphere at 0..360 degrees clockwise from north (implies --science)",
      ),
      @argparse.OptionArg(
        "path",
        long="path",
        about="Vertical depths and independent ray angle: top_m,bottom_m,angle_deg (implies --science)",
      ),
      @argparse.OptionArg(
        "depths",
        long="depths",
        about="Comparison depths in metres, e.g. 10,25,500 (implies --compare)",
      ),
      @argparse.OptionArg(
        "atlas",
        long="atlas",
        about="GSW-C directory for seawater properties and column diagnostics",
      ),
    ],
    positionals=[
      @argparse.PositionArg(
        "files",
        num_args=@argparse.ValueRange(lower=1, upper=32),
        about="Local NetCDF files",
      ),
    ],
  ).parse()
  guard args.values.get("files") is Some(files) else {
    raise @pipeline.Invalid("Expected input files.")
  }
  let science = match args.values.get("path") {
    Some([text]) => Some(@pipeline.settings(text))
    None | Some([]) =>
      if args.flags.get("science") == Some(true) {
        Some(@pipeline.settings("10,1000,2"))
      } else {
        None
      }
    _ => raise @pipeline.Invalid("Expected a single path.")
  }
  let bearing_deg = match args.values.get("bearing") {
    Some([text]) => Some(@pipeline.bearing(text))
    None | Some([]) => None
    _ => raise @pipeline.Invalid("Expected one bearing.")
  }
  let atlas = match args.values.get("atlas") {
    None | Some([]) => None
    Some([dir]) => Some(read_atlas(dir))
    _ => raise @pipeline.Invalid("Expected one atlas directory.")
  }
  @pipeline.run(
    files.length(),
    i => read_file(files[i]),
    atlas,
    levels=args.flags.get("levels") == Some(true),
    compare=args.flags.get("compare") == Some(true),
    requested=args.values.get("depths"),
    science~,
    bearing_deg~,
    emit=line => println(line),
  )
}

///|
fn main {
  run() catch {
    @pipeline.Invalid(message) => diagnostic(message)
    _ => diagnostic("Invalid arguments. See --help.")
  }
}
