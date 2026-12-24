///|
fn run() -> Unit raise {
  let args = @argparse.Command(
    "terrain",
    about="Check a local Argo profile against optional terrain files. Emit the ETOPO1 sample geometry offline.",
    options=[
      @argparse.OptionArg(
        "coast",
        long="coast",
        about="Uncompressed WGS84 PolyLine coastline (.shp)",
      ),
      @argparse.OptionArg(
        "etopo",
        long="etopo",
        about="Local ETOPO1 getSamples response for this profile (.json)",
      ),
    ],
    positionals=[
      @argparse.PositionArg(
        "file",
        num_args=@argparse.ValueRange(lower=1, upper=1),
        about="Local Argo 3.1 CDF-1 or CDF-2 core file",
      ),
    ],
  ).parse()
  guard args.values.get("file") is Some([path]) else {
    raise @geo.Invalid("Expected one Argo file.")
  }
  let data = @localfile.read_file(path)
  guard data.length() > 0 else {
    raise @geo.Invalid("Cannot read Argo file. Expected at most 16 MiB.")
  }
  let coast = match args.values.get("coast") {
    None | Some([]) => None
    Some([path]) => {
      let lines = @geo.shapefile(@localfile.read_file(path)) catch {
        _ =>
          raise @geo.Invalid(
            "Cannot read coastline. Expected a geographic PolyLine .shp of at most 16 MiB.",
          )
      }
      Some(lines)
    }
    _ => raise @geo.Invalid("Expected one coastline file.")
  }
  let etopo = match args.values.get("etopo") {
    None | Some([]) => None
    Some([path]) => {
      let bytes = @localfile.read_file(path, limit=65536)
      guard bytes.length() > 0 else {
        raise @geo.Invalid("Cannot read ETOPO1 JSON. Expected at most 64 KiB.")
      }
      let text = @utf8.decode(bytes) catch {
        _ => raise @geo.Invalid("Expected ETOPO1 JSON in UTF-8.")
      }
      Some(text)
    }
    _ => raise @geo.Invalid("Expected one ETOPO1 response.")
  }
  println(@geo.profile(data, coast~, etopo~).stringify())
}

///|
fn main {
  run() catch {
    @geo.Invalid(message) => @localfile.diagnostic(message)
    _ => @localfile.diagnostic("Invalid terrain arguments. See --help.")
  }
}
