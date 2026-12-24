///|
fn run() -> Unit raise {
  let args = @argparse.Command("enso", options=[
    @argparse.OptionArg(
      "values",
      long="values",
      about="Comma-separated season anomalies in degrees C, one decimal or NA",
      allow_hyphen_values=true,
      default_values=["0.4,0.5,0.7,0.8,0.6,0.5,NA,-0.7,-0.6"],
    ),
  ]).parse()
  let xs = @climate.parse_seasons(args.values["values"][0])
  println("season,anomaly_C,label")
  for i, phase in @climate.classify(xs) {
    let label = match phase {
      Warm => "warm"
      Cold => "cold"
      Unmarked => "unmarked"
      Missing => "missing"
    }
    let value = match xs[i] {
      None => "NA"
      Some(x) => (x.to_double() / 10.0).to_string()
    }
    println("\{i+1},\{value},\{label}")
  }
}

///|
fn main {
  run() catch {
    _ =>
      @cli.invalid(
        "Use --values=0.5,0.8,NA,-0.6 with one decimal place per season.",
      )
  }
}
