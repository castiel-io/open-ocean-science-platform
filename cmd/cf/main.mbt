///|
fn option(values : Array[String]?) -> String raise {
  match values {
    None | Some([]) => ""
    Some([s]) if !s.is_empty() => s
    _ => fail("expected one nonempty option")
  }
}

///|
fn run() -> Unit raise {
  let args = @argparse.Command(
    "cf",
    about="Inspect a signature or read one numeric variable from a local classic NetCDF file (16 MiB maximum).",
    options=[
      @argparse.OptionArg(
        "variable",
        long="variable",
        about="Name of a 1D or 2D variable in CDF-1 or CDF-2.",
      ),
      @argparse.OptionArg(
        "units",
        long="units",
        about="Target units for --variable, for example K, degree_Celsius, dbar, Pa, km or m.",
      ),
    ],
    positionals=[
      @argparse.PositionArg(
        "file",
        num_args=@argparse.ValueRange(lower=1, upper=1),
        about="Local file",
      ),
    ],
  ).parse()
  guard args.values.get("file") is Some([path]) else { fail("expected file") }
  let name = option(args.values.get("variable"))
  let units = option(args.values.get("units"))
  let data = @localfile.read_file(path)
  guard !data.is_empty() else { fail("empty or unreadable file") }
  let (format, signature_offset) = match @argo.detect_container(data) {
    Cdf1 => ("CDF-1", Some(0))
    Cdf2 => ("CDF-2", Some(0))
    Cdf5 => ("CDF-5", Some(0))
    Hdf5(offset) => ("HDF5", Some(offset))
    Unknown => ("unknown", None)
  }
  if name.is_empty() {
    guard units.is_empty() else { fail("units require variable") }
    let result : Json = {
      "kind": "signature",
      "format": Json(format),
      "signature_offset": match signature_offset {
        Some(n) => Json(n)
        None => Json::null()
      },
      "size_bytes": Json(data.length()),
    }
    println(result.stringify())
    return
  }
  if format != "CDF-1" && format != "CDF-2" {
    @localfile.diagnostic(
      "Unsupported data container " +
      format +
      ". Variable decoding requires CDF-1 or CDF-2.",
    )
    return
  }
  let v = @argo.read_variable(data, name, units~)
  let result : Json = {
    "kind": "variable",
    "format": Json(format),
    "name": Json(name),
    "axes": Json(v.axes),
    "shape": Json(v.shape),
    "source_units": Json(v.source_units),
    "units": Json(v.units),
    "scale_factor": Json(v.scale_factor),
    "add_offset": Json(v.add_offset),
    "missing": Json(v.missing),
    "values": Json::array(
      v.values.map(fn(value) {
        match value {
          Some(x) => Json(x)
          None => Json::null()
        }
      }),
    ),
  }
  println(result.stringify())
}

///|
fn main {
  run() catch {
    _ =>
      @localfile.diagnostic(
        "Expected a local file (up to 16 MiB) and optionally one supported variable and units. Check layout, attributes, shape and units. See --help.",
      )
  }
}
