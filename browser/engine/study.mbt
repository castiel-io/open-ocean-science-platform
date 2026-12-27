///|
#export_name("runStudy")
pub fn run_study(
  files : FixedArray[Bytes],
  grid : String,
  boundaries : String,
  section : String,
  path : String,
  bearing : String,
  levels : Bool,
  emit : (String) -> Unit,
) -> String {
  study_batch(
    Array::from_fixed_array(files),
    grid,
    boundaries,
    section,
    path,
    bearing,
    levels,
    false,
    emit,
  )
}

///|
/// Include the relative transport and CT front screen in the same survey.
#export_name("runTransect")
pub fn run_transect(
  files : FixedArray[Bytes],
  grid : String,
  boundaries : String,
  section : String,
  path : String,
  bearing : String,
  levels : Bool,
  emit : (String) -> Unit,
) -> String {
  study_batch(
    Array::from_fixed_array(files),
    grid,
    boundaries,
    section,
    path,
    bearing,
    levels,
    true,
    emit,
  )
}

///|
fn study_batch(
  files : Array[Bytes],
  grid : String,
  boundaries : String,
  section : String,
  path : String,
  bearing : String,
  levels : Bool,
  diagnostics : Bool,
  emit : (String) -> Unit,
) -> String {
  let atlas = @salinity.Atlas::read(grid, boundaries) catch {
    _ => return "Could not read the salinity atlas."
  }
  study_with_atlas(
    files, atlas, section, path, bearing, levels, diagnostics, emit,
  )
}

///|
fn study_with_atlas(
  files : Array[Bytes],
  atlas : @salinity.Atlas,
  section : String,
  path : String,
  bearing : String,
  levels : Bool,
  diagnostics : Bool,
  emit : (String) -> Unit,
) -> String {
  let rows = @hydro.study(
    files,
    atlas,
    section,
    path,
    bearing,
    levels,
    diagnostics~,
  ) catch {
    @pipeline.Invalid(message) => return message
    _ => return "Invalid study."
  }
  for row in rows {
    emit(row)
  }
  ""
}
