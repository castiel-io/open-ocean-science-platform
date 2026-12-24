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
priv suberror InputError {
  Invalid(String)
}

///|
extern "js" fn diagnostic(message : String) -> Unit =
  #| message => { process.stderr.write(message + "\n"); process.exitCode = 2; }

///|
/// Validate the whole batch before writing any output.
fn load(files : Array[String]) -> Array[@reader.Profile] raise {
  guard files.length() >= 1 && files.length() <= 32 else {
    raise Invalid("Expected 1 to 32 input files.")
  }
  let profiles = []
  let seen : Map[String, Bool] = Map([])
  let mut slots = 0
  for i, file in files {
    let bytes = read_file(file)
    guard bytes.length() > 0 else {
      raise Invalid(
        "Cannot read input \{i+1}. Expected a nonempty local file of at most 16 MiB.",
      )
    }
    let rows = @reader.read(bytes) catch {
      _ =>
        raise Invalid(
          "Input \{i+1} failed validation. Expected an unpacked Argo 3.1 CDF-1 core profile.",
        )
    }
    for p in rows {
      let key = "\{p.wmo}/\{p.direction}/\{p.cycle}/\{p.index}"
      guard !seen.contains(key) else {
        raise Invalid("Duplicate profile \{key}.")
      }
      seen[key] = true
      slots += p.slots
      guard slots <= 200000 else {
        raise Invalid("Batch exceeds 200000 original levels.")
      }
      profiles.push(p)
    }
  }
  profiles
}

///|
fn run() -> Unit raise {
  let args = @argparse.Command(
    "argo",
    about="Read local Argo 3.1 CDF-1 profiles and emit JSON Lines.",
    flags=[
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
    raise Invalid("Expected input files.")
  }
  let requested = args.values.get("depths")
  let compare = args.flags.get("compare") == Some(true) ||
    requested is Some([_, ..])
  let grid = depths(requested)
  if compare && !(args.values.get("atlas") is Some([_])) {
    raise Invalid("Comparisons require --atlas.")
  }
  let rows = load(files)
  let casts : Array[@changes.Cast?] = match args.values.get("atlas") {
    None | Some([]) => Array::make(rows.length(), None)
    Some([dir]) => analyze(rows, read_atlas(dir))
    _ => raise Invalid("Expected one atlas directory.")
  }
  let pairs = if compare { comparisons(casts, grid) } else { [] }
  for i, p in rows {
    report(p, args.flags.get("levels") == Some(true), casts[i])
  }
  for pair in pairs {
    println(pair_row(pair).stringify())
    for change in pair.depths {
      println(difference(pair, change).stringify())
    }
  }
}

///|
fn main {
  run() catch {
    Invalid(message) => diagnostic(message)
    _ => diagnostic("Invalid arguments. See --help.")
  }
}
