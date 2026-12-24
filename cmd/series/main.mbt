///|
fn run() -> Unit raise {
  let args = @argparse.Command(
    "series",
    about="Analyze local UTF-8 files up to 8 MiB each. Output JSON Lines.",
    flags=[
      @argparse.FlagArg(
        "detail",
        long="detail",
        about="Include records after the summary",
      ),
    ],
    options=[
      @argparse.OptionArg(
        "kind",
        long="kind",
        about="waves, wave-events, wave-spectrum, wind-power, wave-power, tides, backtest, constituents, tide-selection, enso, heat, marine-heatwaves, marine-extremes or sst-trend",
      ),
    ],
    positionals=[
      @argparse.PositionArg(
        "files",
        num_args=@argparse.ValueRange(lower=1, upper=8),
        about="waves: NDBC stdmet text or regular wave CSV. wind-power: NDBC stdmet. wave-spectrum and wave-power: NDBC WPM spectral density. wave-events: NDBC stdmet with wave reports at most 30 minutes apart. tides: CO-OPS hourly heights then predictions in metric GMT JSON, same station and datum. enso: CPC ONI v6 then RONI v6 HTML. constituents and tide-selection: one hourly_height file. backtest: 1-8 hourly_height station files. marine-heatwaves, marine-extremes and sst-trend: reference and subsequent date,sst_c CSV. heat: 0-700 m and 0-2000 m annual basin tables.",
      ),
    ],
  ).parse()
  guard args.values.get("kind") is Some([kind]) &&
    args.values.get("files") is Some(files) else {
    fail("Expected --kind and local files. See --help.")
  }
  let inputs = []
  for i, path in files {
    let data = @localfile.read_file(path, limit=8388608)
    guard !data.is_empty() else {
      fail("Input \{i+1} must be a nonempty file of at most 8 MiB.")
    }
    let text = @utf8.decode(data) catch {
      _ => fail("Input \{i+1} is not valid UTF-8.")
    }
    inputs.push(text)
  }
  let rows = @records.analyze(
    kind,
    inputs,
    args.flags.get("detail") == Some(true),
  )
  for row in rows {
    println(row.stringify())
  }
}

///|
fn main {
  run() catch {
    Failure(message) => @localfile.diagnostic(message)
    _ => @localfile.diagnostic("Invalid input or arguments. See --help.")
  }
}
