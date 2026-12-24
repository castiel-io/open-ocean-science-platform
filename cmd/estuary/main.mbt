///|
fn station(raw : StringView, comma : Bool) -> @mix.Station raise {
  guard raw.length() <= 96 &&
    raw.split_once(if comma { "," } else { ":" }) is Some((distance, value)) else {
    fail("Expected distance and salinity.")
  }
  let v = value.trim()
  {
    km: @string.parse_double(distance.trim()),
    salinity: if v == "NA" || v.is_empty() {
      None
    } else {
      Some(@string.parse_double(v))
    },
  }
}

///|
fn file(path : String) -> Array[@mix.Station] raise {
  let data = @localfile.read_file(path, limit=4194304)
  guard !data.is_empty() else {
    fail("Expected a nonempty UTF-8 CSV up to 4 MiB.")
  }
  let rows = []
  let mut head = false
  for line in @utf8.decode(data).trim_end().split("\n") {
    if head {
      guard rows.length() < 65536 else { fail("Too many stations.") }
      rows.push(station(line.trim(), true))
    } else {
      guard line.trim() == "distance_km,salinity" else {
        fail("Expected distance_km,salinity.")
      }
      head = true
    }
  }
  rows
}

///|
fn run() -> Unit raise {
  let args = @argparse.Command(
    "estuary",
    about="Trace freshwater plume intervals along a salinity transect.",
    flags=[
      @argparse.FlagArg("demo", long="demo", about="Use a synthetic transect"),
      @argparse.FlagArg(
        "detail",
        long="detail",
        about="Include individual stations",
      ),
    ],
    options=[
      @argparse.OptionArg(
        "line",
        long="line",
        about="Comma-separated km:salinity pairs. Use NA for missing values.",
      ),
      @argparse.OptionArg(
        "file",
        long="file",
        about="Local distance_km,salinity CSV",
      ),
      @argparse.OptionArg(
        "endmembers",
        long="endmembers",
        about="River,sea Practical Salinity",
        default_values=["0,35"],
      ),
      @argparse.OptionArg(
        "threshold",
        long="threshold",
        about="Minimum freshwater fraction",
        default_values=["0.2"],
      ),
      @argparse.OptionArg(
        "max-gap",
        long="max-gap",
        about="Maximum station separation in km",
        default_values=["20"],
      ),
      @argparse.OptionArg(
        "exchange",
        long="exchange",
        about="Add Knudsen balance for river discharge (m^3/s), inflow salinity, outflow salinity",
      ),
    ],
  ).parse()
  let demo = args.flags.get("demo") == Some(true)
  let stations = match
    (demo, args.values.get("line"), args.values.get("file")) {
    (false, None | Some([]), Some([name])) => file(name)
    (true, None | Some([]), None | Some([]))
    | (false, Some([_]), None | Some([])) => {
      let line = if demo {
        "0:5,5:20,15:30,20:NA,25:34,30:24,35:34"
      } else {
        args.values["line"][0]
      }
      let p = []
      for raw in line.split(",") {
        p.push(station(raw, false))
      }
      p
    }
    _ => fail("Choose one of --demo, --line or --file.")
  }
  guard args.values["endmembers"][0].split(",").to_array() is [a, b] else {
    fail("Expected two endmembers.")
  }
  let river = @string.parse_double(a)
  let rows = @mix.transect(
    stations,
    river,
    @string.parse_double(b),
    @string.parse_double(args.values["threshold"][0]),
    @string.parse_double(args.values["max-gap"][0]),
    detail=args.flags.get("detail") == Some(true),
  )
  match args.values.get("exchange") {
    None | Some([]) => ()
    Some([value]) => {
      guard value.split(",").to_array() is [q, si, so] else {
        fail("Expected three exchange parameters.")
      }
      let discharge = @string.parse_double(q)
      let inflow = @string.parse_double(si)
      let outflow = @string.parse_double(so)
      guard @mix.exchange(discharge, river, inflow, outflow) is Some(flow) else {
        fail("Invalid discharge or layer salinity contrast.")
      }
      rows.push({
        "kind": "exchange",
        "river_m3_s": Json(discharge),
        "river_salinity": Json(river),
        "inflow_salinity": Json(inflow),
        "outflow_salinity": Json(outflow),
        "inflow_m3_s": Json(flow.inflow_m3_s),
        "outflow_m3_s": Json(flow.outflow_m3_s),
        "volume_residual_m3_s": Json(flow.volume_residual_m3_s),
        "salinity_flux_residual_m3_s": Json(flow.salinity_flux_residual_m3_s),
      })
    }
    _ => fail("Expected one --exchange.")
  }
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
