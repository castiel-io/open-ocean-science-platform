///|
fn example() -> Array[@gmsl.Epoch] {
  Array::makei(30 * 12, fn(i) {
    let t = (i / 12).to_double()
    {
      decimal_year: 1993.0 + (i.to_double() + 0.5) / 12,
      level_mm: Some(2.0 * t + 0.05 * t * t),
    }
  })
}

///|
fn run() -> Unit raise {
  let args = @argparse.Command(
    "sealevel",
    about="Estimate annual mean sea level anomalies, linear trend and acceleration.",
    flags=[
      @argparse.FlagArg(
        "demo",
        long="demo",
        about="Use a synthetic 1993-2022 series",
      ),
      @argparse.FlagArg("detail", long="detail", about="Include annual rows"),
    ],
    options=[
      @argparse.OptionArg(
        "file",
        long="file",
        about="NOAA LSA global reference CSV or decimal_year,gmsl_mm (UTF-8, up to 8 MiB)",
      ),
      @argparse.OptionArg(
        "baseline",
        long="baseline",
        about="First,last reference year",
        default_values=["1993,2012"],
      ),
    ],
  ).parse()
  guard args.values.get("baseline") is Some([r]) &&
    r.split(",").to_array() is [a, b] else {
    fail("Expected --baseline=first,last.")
  }
  let demo = args.flags.get("demo") == Some(true)
  let epochs = match (demo, args.values.get("file")) {
    (true, None | Some([])) => example()
    (false, Some([path])) => {
      let data = @localfile.read_file(path, limit=8388608)
      guard !data.is_empty() else {
        fail("Expected a nonempty CSV up to 8 MiB.")
      }
      @gmsl.parse(@utf8.decode(data))
    }
    _ => fail("Choose either --demo or --file.")
  }
  let rows = @gmsl.estimate(
    epochs,
    first=@string.parse_int(a),
    last=@string.parse_int(b),
    detail=args.flags.get("detail") == Some(true),
  )
  for row in rows {
    println(row.stringify())
  }
}

///|
fn main {
  run() catch {
    Failure(s) => @localfile.diagnostic(s)
    _ => @localfile.diagnostic("Invalid input or arguments. See --help.")
  }
}
