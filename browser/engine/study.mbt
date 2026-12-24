///|
#export_name("runStudy")
pub fn run_study(
  files : Array[Bytes],
  grid : String,
  boundaries : String,
  section : String,
  path : String,
  bearing : String,
  levels : Bool,
  emit : (String) -> Unit,
) -> String {
  let atlas = @salinity.Atlas::read(grid, boundaries) catch {
    _ => return "Could not read the salinity atlas."
  }
  let rows = @hydro.study(files, atlas, section, path, bearing, levels) catch {
    @pipeline.Invalid(message) => return message
    _ => return "Invalid study."
  }
  for row in rows {
    emit(row)
  }
  ""
}
