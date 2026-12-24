///|
/// Read the two text inputs as data. Normalize checkout line endings
/// before checking against the published GSW-C files.
extern "js" fn verified(data : Bytes, expected : String) -> String =
  #| (data, expected) => {
  #|   const text = Buffer.from(data).toString("utf8").replace(/\r\n/g, "\n");
  #|   const hash = process.getBuiltinModule("crypto").createHash("sha256");
  #|   return hash.update(text).digest("hex") === expected ? text : "";
  #| }

///|
pub fn read_atlas(dir : String) -> @salinity.Atlas raise {
  guard !dir.is_empty() else {
    raise @pipeline.Invalid("Expected a GSW-C directory.")
  }
  let grid = verified(
    @localfile.read_file(dir + "/gsw_saar_data.h"),
    @pipeline.GRID_SHA256,
  )
  let bounds = verified(
    @localfile.read_file(dir + "/gsw_internal_const.h"),
    @pipeline.BOUNDARIES_SHA256,
  )
  guard !grid.is_empty() && !bounds.is_empty() else {
    raise @pipeline.Invalid(
      "Missing or mismatched GSW-C files. Check both headers against the version in the README.",
    )
  }
  @salinity.Atlas::read(grid, bounds) catch {
    _ => raise @pipeline.Invalid("Could not parse the salinity atlas.")
  }
}
