///|
#export_name("gridHash")
pub fn grid_hash() -> String {
  @pipeline.GRID_SHA256
}

///|
#export_name("boundariesHash")
pub fn boundaries_hash() -> String {
  @pipeline.BOUNDARIES_SHA256
}

///|
/// Receive already verified atlas text from the host. All CDF decoding,
/// quality checks, conversions and cycle pairing share the CLI code.
#export_name("runBatch")
pub fn run_batch(
  files : Array[Bytes],
  grid : String,
  boundaries : String,
  levels : Bool,
  compare : Bool,
  depths : String,
  path : String,
  bearing : String,
  emit : (String) -> Unit,
) -> String {
  let science = if path.is_empty() {
    None
  } else {
    let option = @pipeline.settings(path) catch {
      @pipeline.Invalid(message) => return message
      _ => return "Invalid path."
    }
    Some(option)
  }
  let bearing_deg = if bearing.is_empty() {
    None
  } else {
    Some(@pipeline.bearing(bearing)) catch {
      _ => return "Invalid bearing."
    }
  }
  let atlas = if grid.is_empty() && boundaries.is_empty() {
    None
  } else {
    let parsed = @salinity.Atlas::read(grid, boundaries) catch {
      _ => return "Could not read the salinity atlas."
    }
    Some(parsed)
  }
  @pipeline.run(
    files.length(),
    i => files[i],
    atlas,
    levels~,
    compare~,
    science~,
    bearing_deg~,
    requested=if depths.is_empty() { None } else { Some([depths]) },
    emit~,
  ) catch {
    @pipeline.Invalid(message) => return message
    _ => return "Invalid batch."
  }
  ""
}
