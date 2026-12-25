///|
/// Decompress incrementally and propagate bad input and checksum failures.
/// The scanner receives decompressed bytes, including split lines.
extern "js" fn stream(
  path : String,
  push : (Bytes) -> Bool,
  done : (Bool) -> Unit,
) -> Unit =
  #| (path, push, done) => {
  #|   async function scan() {
  #|     const fs = process.getBuiltinModule("fs");
  #|     const { pipeline } = process.getBuiltinModule("stream/promises");
  #|     const zlib = process.getBuiltinModule("zlib");
  #|     if (!fs.statSync(path).isFile()) throw new Error();
  #|     const input = fs.createReadStream(path, {highWaterMark: 262144});
  #|     const stages = /\.gz$/i.test(path) ? [zlib.createGunzip({chunkSize: 262144})] : [];
  #|     await pipeline(input, ...stages, async source => {
  #|       for await (const bytes of source) {
  #|         if (!push(bytes)) throw new Error();
  #|       }
  #|     });
  #|   }
  #|   scan().then(() => done(true), () => done(false));
  #| }

///|
extern "js" fn diagnostic(message : String) -> Unit =
  #| message => { process.stderr.write(message + "\n"); process.exitCode = 2; }

///|
fn run() -> Unit raise {
  let args = @argparse.Command(
    "catalog",
    about="Search an Argo GDAC core profile index. All filters intersect.",
    flags=[
      @argparse.FlagArg(
        "track",
        long="track",
        about="Connect consecutive cycles of one WMO and direction (default A). Omit --limit and --order.",
      ),
    ],
    positionals=[
      @argparse.PositionArg("index", about="Local index (.txt or .txt.gz)"),
    ],
    options=[
      @argparse.OptionArg(
        "box",
        long="box",
        about="West,south,east,north in degrees",
      ),
      @argparse.OptionArg(
        "near",
        long="near",
        about="Longitude,latitude,radius_km",
      ),
      @argparse.OptionArg("wmo", long="wmo", about="Float identifier"),
      @argparse.OptionArg(
        "cycle",
        long="cycle",
        about="Cycle number, including zero",
      ),
      @argparse.OptionArg(
        "direction",
        long="direction",
        about="A for ascent, D for descent",
      ),
      @argparse.OptionArg(
        "start",
        long="start",
        about="First observation UTC day or timestamp",
      ),
      @argparse.OptionArg(
        "end",
        long="end",
        about="Last observation UTC day or timestamp",
      ),
      @argparse.OptionArg(
        "changed-from",
        long="changed-from",
        about="First update UTC day or timestamp",
      ),
      @argparse.OptionArg(
        "changed-to",
        long="changed-to",
        about="Last update UTC day or timestamp",
      ),
      @argparse.OptionArg(
        "order",
        long="order",
        about="time (earliest first, default) or distance (nearest first, requires --near)",
      ),
      @argparse.OptionArg(
        "limit",
        long="limit",
        about="Maximum entries to emit after filtering and ranking (0 to 100000, default 100)",
      ),
    ],
  ).parse()
  guard args.values.get("index") is Some([path]) else {
    fail("expected index file")
  }
  let options : Map[String, String] = Map([])
  for name, values in args.values {
    if name == "index" || values.is_empty() {
      continue
    }
    guard values is [value] else { fail("expected a single value") }
    options[name] = value
  }
  if args.flags.get("track") == Some(true) {
    options["track"] = "1"
  }
  let scanner = @index.from_options(options)
  fn push(bytes : Bytes) -> Bool {
    scanner.push(bytes) catch {
      _ => return false
    }
    true
  }
  fn done(ok : Bool) -> Unit {
    guard ok else {
      return diagnostic(
        "Could not read a complete GDAC core index. Check the format and compression.",
      )
    }
    let result = scanner.finish() catch {
      _ => return diagnostic("Incomplete or malformed GDAC core index.")
    }
    result.report(line => println(line))
  }
  stream(path, push, done)
}

///|
fn main {
  run() catch {
    _ =>
      diagnostic(
        "Invalid index query. Check the filters and date ranges with --help.",
      )
  }
}
