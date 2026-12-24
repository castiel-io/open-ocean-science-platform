///|
#export_name("surfaceJSON")
pub fn surface_json(request : String) -> String {
  let result = @surface.execute(request) catch { _ => return "" }
  result.stringify()
}
