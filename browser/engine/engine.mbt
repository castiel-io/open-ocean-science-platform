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
  fn load() -> @salinity.Atlas? raise {
    if grid.is_empty() && boundaries.is_empty() {
      None
    } else {
      Some(@salinity.Atlas::read(grid, boundaries))
    }
  }
  analyze_profiles(files, load, levels, compare, depths, path, bearing, emit)
}

///|
/// Bind one verified, parsed atlas to a caller-owned function. No global
/// atlas or input file is kept by the engine between independent sessions.
#export_name("openProfileAtlas")
pub fn open_profile_atlas(
  grid : String,
  boundaries : String,
  ready : (
    (Array[Bytes], Bool, Bool, String, String, String, (String) -> Unit) -> String,
  ) -> Unit,
) -> Bool {
  open_workspace_atlas(grid, boundaries, (profile, _) => ready(profile))
}

///|
/// Bind both entry points to one immutable atlas. Each invocation still
/// decodes, screens and computes its own files before emitting any rows.
#export_name("openWorkspaceAtlas")
pub fn open_workspace_atlas(
  grid : String,
  boundaries : String,
  ready : (
    (Array[Bytes], Bool, Bool, String, String, String, (String) -> Unit) -> String,
    (Array[Bytes], String, String, String, Bool, Bool, (String) -> Unit) -> String,
  ) -> Unit,
) -> Bool {
  let atlas = @salinity.Atlas::read(grid, boundaries) catch {
    _ => return false
  }
  ready(
    (files, levels, compare, depths, path, bearing, emit) => {
      analyze_profiles(
        files,
        () => Some(atlas),
        levels,
        compare,
        depths,
        path,
        bearing,
        emit,
      )
    },
    (files, depths, path, bearing, levels, diagnostics, emit) => {
      study_with_atlas(
        files, atlas, depths, path, bearing, levels, diagnostics, emit,
      )
    },
  )
  true
}

///|
fn analyze_profiles(
  files : Array[Bytes],
  load : () -> @salinity.Atlas? raise,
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
  let atlas = load() catch { _ => return "Could not read the salinity atlas." }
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
