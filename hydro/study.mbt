///|
/// Return one complete local survey in input order or fail as a unit.
/// The optional diagnostics are excluded from legacy study snapshots.
pub fn study(
  files : Array[Bytes],
  atlas : @salinity.Atlas,
  section : String,
  path : String,
  bearing : String,
  levels : Bool,
  diagnostics~ : Bool = false,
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
  if diagnostics {
    for row in transect_diagnostics(rows, casts, sites, depths) {
      result.push(row.stringify())
    }
  }
  result
}

///|
/// Use the same QC and original station order for both diagnostics. The
/// transport grid is in dbar and independent of the depth samples in metres.
fn transect_diagnostics(
  rows : Array[@argo.Profile],
  casts : Array[@changes.Cast?],
  sites : Array[Site],
  depths : Array[Double],
) -> Array[Json] raise {
  let out = transport_for_sites(rows, casts, sites, 700, [10, 50, 100, 300, 700])
  out.append(front_rows(sites, depths, { field: "ct", threshold: 0.005, }))
  out
}
