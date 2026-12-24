///|
fn read_table(path : String) -> Array[StringView] raise {
  let data = @localfile.read_file(path, limit=4194304)
  guard data.length() > 0 else { fail("empty or oversized table") }
  let rows = @utf8.decode(data).trim_end().split("\n").to_array()
  guard rows.length() > 1 && rows.length() <= 65537 else {
    fail("invalid size")
  }
  rows
}

///|
/// Accept a single user-supplied cast or the numeric schema of the example tables.
fn cast(path : String) -> Array[@acoustics.Sample] raise {
  let lines = read_table(path)
  let header = lines[0].trim_end()
  let full = header ==
    "wmo,cycle,profile_index,level_index,lat,lon,p_dbar,t90_C,SP,SA_g_kg,CT_C,rho_kg_m3,sound_m_s,depth_m"
  guard full || header == "level,depth_m,speed_m_s" else {
    fail("invalid sound header")
  }
  let values = []
  let first = lines[1].trim_end().split(",").to_array()
  for i in 1..<lines.length() {
    let cells = lines[i].trim_end().split(",").to_array()
    guard cells.length() == (if full { 14 } else { 3 }) else {
      fail("invalid column count")
    }
    if full {
      for k in [0, 1, 2, 4, 5] {
        guard cells[k] == first[k] && !cells[k].is_empty() else {
          fail("multiple casts")
        }
      }
    }
    let p : @acoustics.Sample = {
      level: @string.parse_int(cells[if full { 3 } else { 0 }]),
      depth_m: @string.parse_double(cells[if full { 13 } else { 1 }]),
      speed_m_s: @string.parse_double(cells[if full { 12 } else { 2 }]),
    }
    values.push(p)
  }
  values
}

///|
fn point(row : StringView) -> @acoustics.BottomPoint raise {
  guard row.split(",").to_array() is [x, z] else {
    fail("expected range,depth")
  }
  let depth_m = if z == "NA" { None } else { Some(@string.parse_double(z)) }
  { range_m: @string.parse_double(x), depth_m, }
}

///|
fn report(path : @acoustics.BottomPath) -> Json {
  let status = match path.stop {
    Reflection => "reflection"
    Grazing => "grazing"
    Corner => "corner"
    Uncovered => "bottom_coverage"
    FreeEnd(Turn) => "turn"
    FreeEnd(Edge) => "profile_edge"
    FreeEnd(Gap) => "profile_gap"
    FreeEnd(Contact) => "critical_sample"
  }
  {
    "stop": Json(status),
    "range_m": Json(path.endpoint.range_m),
    "depth_m": Json(path.endpoint.depth_m),
    "time_s": Json(path.endpoint.time_s),
    "segment": match path.segment {
      Some(x) => Json(x)
      None => Json::null()
    },
    "incident_deg": match path.incident_deg {
      Some(x) => Json(x)
      None => Json::null()
    },
    "reflected_deg": match path.reflected_deg {
      Some(x) => Json(x)
      None => Json::null()
    },
  }
}

///|
fn run() -> Unit raise {
  let args = @argparse.Command(
    "bottom",
    about="First bottom contact in a vertical plane. Local unquoted CSV, up to 4 MiB per file.",
    options=[
      @argparse.OptionArg(
        "bed",
        long="bed",
        about="Quoted range_m,depth_m|... along the ray bearing. Use NA for missing depths.",
      ),
      @argparse.OptionArg(
        "bed-file",
        long="bed-file",
        about="CSV with header range_m,depth_m in place of --bed",
      ),
      @argparse.OptionArg(
        "angle",
        long="angle",
        about="Launch angle from horizontal in degrees (0.1 to 10)",
        default_values=["3"],
      ),
    ],
    positionals=[
      @argparse.PositionArg(
        "file",
        num_args=@argparse.ValueRange(lower=1, upper=1),
        about="Single sound profile with header level,depth_m,speed_m_s or the example table schema",
      ),
    ],
  ).parse()
  guard args.values.get("file") is Some([path]) &&
    args.values.get("angle") is Some([angle]) else {
    fail("expected one profile and launch angle")
  }
  let bed = []
  match (args.values.get("bed"), args.values.get("bed-file")) {
    (Some([text]), None | Some([])) =>
      for row in text.split("|") {
        bed.push(point(row))
      }
    (None | Some([]), Some([file])) => {
      let lines = read_table(file)
      guard lines[0].trim_end() == "range_m,depth_m" else {
        fail("invalid bed header")
      }
      for i in 1..<lines.length() {
        bed.push(point(lines[i].trim_end()))
      }
    }
    _ => fail("expected one bed")
  }
  let degrees = @string.parse_double(angle)
  guard @acoustics.trace_bottom(cast(path), degrees, bed) is Some(pair) else {
    fail("invalid bathymetry, source or sound profile")
  }
  let result : Json = {
    "kind": "bottom",
    "source_level": Json(pair.source.level),
    "source_m": Json(pair.source.depth_m),
    "angle_deg": Json(degrees),
    "upper": report(pair.upper),
    "lower": report(pair.lower),
  }
  println(result.stringify())
}

///|
fn main {
  run() catch {
    _ =>
      @localfile.diagnostic(
        "Expected one ordered sound profile and either --bed or --bed-file. Check depths, ranges, source and angle. See --help.",
      )
  }
}
