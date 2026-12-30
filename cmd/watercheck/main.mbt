///|
/// Read measurements only. Reference values stay with the comparison process.
fn run() -> Unit raise {
  let args = @argparse.Command("watercheck", positionals=[
    @argparse.PositionArg("atlas", about="GSW-C directory"),
    @argparse.PositionArg("points", about="JSON rows [SP, t90, p, lon, lat]"),
  ]).parse()
  guard args.values.get("atlas") is Some([dir]) &&
    args.values.get("points") is Some([path]) else {
    fail("Expected atlas and sample file.")
  }
  let atlas = @localatlas.read_atlas(dir)
  let input = @utf8.decode(@localfile.read_file(path, limit=1048576))
  let points : Array[Array[Double]] = @json.from_json(@json.parse(input))
  guard !points.is_empty() else { fail("Empty sample file.") }
  let result : Array[Array[Double]] = []
  for i, point in points {
    guard point is [sp, t, p, lon, lat] &&
      atlas.salinity(sp, p, lon, lat) is Some(sa) &&
      @seawater.conservative_temperature(sa, t, p) is Some(ct) &&
      @seawater.state(sa, ct, p) is Some(state) &&
      @seawater.depth_m(p, lat) is Some(depth) else {
      fail("Invalid sample at row \{i}.")
    }
    result.push([sa, ct, state.rho_kg_m3, state.speed_m_s, depth])
  }
  println(Json(result).stringify())
}

///|
fn main {
  run() catch {
    Failure(s) => @localfile.diagnostic(s)
    _ => @localfile.diagnostic("Check the sample JSON and GSW-C headers.")
  }
}
