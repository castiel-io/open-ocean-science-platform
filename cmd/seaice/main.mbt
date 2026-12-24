///|
fn demo() -> Array[Array[@ice.Month]] {
  ["N", "S"].map(region => {
    Array::makei(40, fn(i) {
      let e = if region == "N" {
        8.0 - 0.05 * i.to_double()
      } else {
        17.0 + 0.01 * i.to_double()
      }
      {
        region,
        year: 1981 + i,
        month: 9,
        extent: Some(e),
        area: if i == 10 {
          None
        } else {
          Some(0.75 * e)
        },
      }
    })
  })
}

///|
fn run() -> Unit raise {
  let args = @argparse.Command(
    "seaice",
    about="Compare monthly sea ice extent and area within each hemisphere and calendar month.",
    flags=[
      @argparse.FlagArg(
        "demo",
        long="demo",
        about="Use two synthetic September series",
      ),
      @argparse.FlagArg(
        "detail",
        long="detail",
        about="Include monthly anomalies for each year",
      ),
    ],
    options=[
      @argparse.OptionArg(
        "baseline",
        long="baseline",
        about="First,last reference year",
        default_values=["1981,2010"],
      ),
    ],
    positionals=[
      @argparse.PositionArg(
        "files",
        num_args=@argparse.ValueRange(lower=0, upper=24),
        about="1 to 24 Sea Ice Index v4 monthly CSV files (UTF-8, up to 256 KiB each)",
      ),
    ],
  ).parse()
  guard args.values.get("baseline") is Some([r]) &&
    r.split(",").to_array() is [a, b] else {
    fail("Expected --baseline=first,last.")
  }
  let paths = args.values.get("files").unwrap_or([])
  let tables = if args.flags.get("demo") == Some(true) {
    guard paths.is_empty() else { fail("Choose --demo or local files.") }
    demo()
  } else {
    guard !paths.is_empty() else { fail("Supply monthly CSV files or --demo.") }
    let tables = []
    for path in paths {
      let data = @localfile.read_file(path, limit=262144)
      guard !data.is_empty() else {
        fail("Expected nonempty CSV up to 256 KiB.")
      }
      tables.push(@ice.parse(@utf8.decode(data)))
    }
    tables
  }
  let rows = @ice.analyze(
    tables,
    first=@string.parse_int(a),
    last=@string.parse_int(b),
    detail=args.flags.get("detail") == Some(true),
  )
  for r in rows {
    println(r.stringify())
  }
}

///|
fn main {
  run() catch {
    Failure(s) => @localfile.diagnostic(s)
    _ => @localfile.diagnostic("Invalid input or arguments. See --help.")
  }
}
