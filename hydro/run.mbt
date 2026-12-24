///|
fn values(text : String, limit : Int32) -> Array[Double] raise {
  let result = []
  for part in text.split(",") {
    guard result.length() < limit && part.length() > 0 && part.length() <= 64 else {
      raise @pipeline.Invalid(
        "Invalid number of values or numeric field length.",
      )
    }
    let n = @string.parse_double(part) catch {
      _ => raise @pipeline.Invalid("Expected comma-separated numbers.")
    }
    result.push(n)
  }
  result
}

///|
fn parse_window(text : String) -> Window raise {
  if text.is_empty() {
    return { top_m: 10, bottom_m: 700, reference_m: 10, threshold_kg_m3: 0.03, }
  }
  guard values(text, 4) is [top_m, bottom_m, reference_m, threshold_kg_m3] else {
    raise @pipeline.Invalid(
      "Expected top_m,bottom_m,reference_m,threshold_kg_m3.",
    )
  }
  let w : Window = { top_m, bottom_m, reference_m, threshold_kg_m3, }
  guard w.valid() else {
    raise @pipeline.Invalid("Invalid heat interval or mixed layer settings.")
  }
  w
}

///|
fn parse_pressures(text : String) -> (Double, Array[Double]) raise {
  let ps = values(text, 65)
  guard ps.length() >= 2 else {
    raise @pipeline.Invalid(
      "Expected reference pressure, then 1..64 target pressures.",
    )
  }
  let targets = []
  for i, p in ps {
    guard p >= 0 && p <= 10000 && !targets.contains(p) else {
      raise @pipeline.Invalid(
        "Expected distinct pressure targets within 0..10000 dbar.",
      )
    }
    if i > 0 {
      targets.push(p)
    }
  }
  (ps[0], targets)
}

///|
/// Each window is top,bottom,reference in metres and density increment in
/// kg/m³. Empty window selects 10,700,10,0.03. Optional flow is reference
/// pressure followed by target pressures in dbar. File order defines A→B.
/// Optional section depths are increasing metres below the sea surface.
/// A front criterion selects a property and absolute gradient threshold per kilometre.
/// Reject the complete request on a bad file or unsupported flow section.
pub fn run(
  files : Array[Bytes],
  atlas : @salinity.Atlas,
  window : String,
  flow : String,
  section~ : String = "",
  front~ : String = "",
  between~ : String = "",
  sigma~ : String = "",
  transport~ : String = "",
  modes~ : String = "",
  wavelength~ : String = "",
  mixing~ : String = "",
  objective~ : String = "",
  domain~ : String = "",
) -> Array[Json] raise {
  let w = parse_window(window)
  let grid = if section.is_empty() {
    None
  } else {
    Some(section_depths(section))
  }
  let rule = if front.is_empty() {
    None
  } else {
    guard grid is Some(_) else {
      raise @pipeline.Invalid("A front threshold requires section depths.")
    }
    Some(criterion(front))
  }
  let blend = if between.is_empty() && sigma.is_empty() {
    None
  } else {
    guard grid is Some(_) && !between.is_empty() && !sigma.is_empty() else {
      raise @pipeline.Invalid(
        "Horizontal interpolation requires section, between and sigma.",
      )
    }
    Some(blend_settings(between, sigma, files.length()))
  }
  let triangle = if mixing.is_empty() { None } else { Some(endmembers(mixing)) }
  let waves = if modes.is_empty() { None } else { Some(wave_settings(modes)) }
  let lengths = if wavelength.is_empty() {
    []
  } else {
    guard waves is Some(_) else {
      raise @pipeline.Invalid("Wavelengths require vertical mode settings.")
    }
    wavelengths(wavelength)
  }
  let integration = if transport.is_empty() {
    None
  } else {
    Some(transport_grid(transport))
  }
  let request = if flow.is_empty() {
    None
  } else {
    guard files.length() == 2 else {
      raise @pipeline.Invalid("Expected two flow files, in section order.")
    }
    Some(parse_pressures(flow))
  }
  let mapping = if objective.is_empty() && domain.is_empty() {
    None
  } else {
    guard grid is Some(z) else {
      raise @pipeline.Invalid("Objective mapping requires section depths.")
    }
    Some(grid_plan(objective, domain, z.length()))
  }
  let rows = @pipeline.load(files.length(), i => files[i])
  let converted = @pipeline.analyze(rows, atlas)
  let casts = []
  let stations = []
  for i, c in converted {
    if c is Some(cast) {
      casts.push(cast)
      if request is Some(_) && cast.primary {
        stations.push(station(rows[i], cast))
      }
    }
  }
  guard !casts.is_empty() else { raise @pipeline.Invalid("No usable casts.") }
  let result = budgets(casts, w)
  if request is Some((reference, pressures)) {
    guard stations is [a, b] else {
      raise @pipeline.Invalid("Expected a usable primary station in each file.")
    }
    for row in flow_rows(a, b, reference, pressures) {
      result.push(row)
    }
  }
  if triangle is Some(tri) {
    for i, p in rows {
      if p.index == 0 && p.scheme == "Primary sampling" {
        result.push(mixing_row(p, converted[i], tri))
      }
    }
  }
  if waves is Some(wave) {
    for i, p in rows {
      if p.index == 0 && p.scheme == "Primary sampling" {
        result.push(wave_row(p, converted[i], wave, lengths~))
      }
    }
  }
  if integration is Some((reference, edges)) {
    for row in transport_rows(rows, converted, files.length(), reference, edges) {
      result.push(row)
    }
  }
  if grid is Some(depths) {
    let sites = transect(rows, converted, depths, files.length())
    for i, site in sites {
      result.push(section_row(site, i, depths))
    }
    if mapping is Some(plan) {
      for row in objective_rows(sites, depths, plan) {
        result.push(row)
      }
    }
    if blend is Some(cfg) {
      for row in between_rows(sites, depths, cfg) {
        result.push(row)
      }
    }
    if rule is Some(limit) {
      for row in front_rows(sites, depths, limit) {
        result.push(row)
      }
    }
  }
  result
}
