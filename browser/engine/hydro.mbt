///|
#export_name("runHydro")
pub fn run_hydro(
  files : Array[Bytes],
  grid : String,
  boundaries : String,
  window : String,
  flow : String,
  section : String,
  front : String,
  emit : (String) -> Unit,
) -> String {
  let atlas = @salinity.Atlas::read(grid, boundaries) catch {
    _ => return "Could not read the salinity atlas."
  }
  let rows = @hydro.run(files, atlas, window, flow, section~, front~) catch {
    @pipeline.Invalid(message) => return message
    _ => return "Invalid hydrographic section."
  }
  for row in rows {
    emit(row.stringify())
  }
  ""
}
