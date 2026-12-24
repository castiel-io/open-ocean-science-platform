///|
/// Return one complete local survey in input order or fail as a unit.
pub fn study(
  files : Array[Bytes],
  atlas : @salinity.Atlas,
  section : String,
  path : String,
  bearing : String,
  levels : Bool,
) -> Array[String] raise {
  let depths = section_depths(section)
  let (rows, casts, result) = @pipeline.survey(
    files, atlas, path, bearing, levels,
  )
  let sites = transect(rows, casts, depths, files.length())
  guard casts.any(c => c is Some(_)) else {
    raise @pipeline.Invalid("No usable casts.")
  }
  for i, site in sites {
    result.push(section_row(site, i, depths).stringify())
  }
  result
}
