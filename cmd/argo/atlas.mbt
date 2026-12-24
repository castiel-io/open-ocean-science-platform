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
fn read_atlas(dir : String) -> @salinity.Atlas raise {
  guard !dir.is_empty() else { raise Invalid("Expected a GSW-C directory.") }
  let grid = verified(
    read_file(dir + "/gsw_saar_data.h"),
    "c70ee3416788371ffd6471bddf490e0c9173e823ce0a7b0a0880abfa21656b29",
  )
  let bounds = verified(
    read_file(dir + "/gsw_internal_const.h"),
    "6c0ceff0c3a85fa6f4036793eb325ea61942fb58c802263cf3265755b79b56c5",
  )
  guard !grid.is_empty() && !bounds.is_empty() else {
    raise Invalid(
      "Missing or mismatched GSW-C files. Check both headers against the version in the README.",
    )
  }
  @salinity.Atlas::read(grid, bounds) catch {
    _ => raise Invalid("Could not parse the salinity atlas.")
  }
}

///|
fn analyze(
  rows : Array[@reader.Profile],
  atlas : @salinity.Atlas,
) -> Array[@changes.Cast?] raise {
  let casts = []
  for p in rows {
    if p.status != "included" {
      casts.push(None)
      continue
    }
    guard @observations.convert(p, atlas) is Some(cast) else {
      raise Invalid(
        "Could not convert all levels of \{p.wmo}/\{p.cycle}/\{p.index}. Check geographical coverage and water properties.",
      )
    }
    casts.push(Some(cast))
  }
  casts
}
