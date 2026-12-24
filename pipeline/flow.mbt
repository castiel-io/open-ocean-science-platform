///|
pub(all) suberror InputError {
  Invalid(String)
}

///|
/// SHA-256 of the original GSW-C 3.06.16 inputs with LF line endings.
pub const GRID_SHA256 : String = "c70ee3416788371ffd6471bddf490e0c9173e823ce0a7b0a0880abfa21656b29"

///|
pub const BOUNDARIES_SHA256 : String = "6c0ceff0c3a85fa6f4036793eb325ea61942fb58c802263cf3265755b79b56c5"

///|
/// Validate the whole batch before writing any output.
pub fn load(
  count : Int32,
  read : (Int32) -> Bytes,
) -> Array[@reader.Profile] raise {
  guard count >= 1 && count <= 32 else {
    raise Invalid("Expected 1 to 32 input files.")
  }
  let profiles = []
  let seen : Map[String, Bool] = Map([])
  let mut slots = 0
  for i in 0..<count {
    let bytes = read(i)
    guard bytes.length() > 0 else {
      raise Invalid(
        "Cannot read input \{i+1}. Expected a nonempty local file of at most 16 MiB.",
      )
    }
    let rows = @reader.read(bytes) catch {
      _ =>
        raise Invalid(
          "Input \{i+1} failed validation. Expected an unpacked Argo 3.1 CDF-1 or CDF-2 core profile.",
        )
    }
    for p in rows {
      let key = "\{p.wmo}/\{p.direction}/\{p.cycle}/\{p.index}"
      guard !seen.contains(key) else {
        raise Invalid("Duplicate profile \{key}.")
      }
      seen[key] = true
      slots += p.slots
      guard slots <= 200000 else {
        raise Invalid("Batch exceeds 200000 original levels.")
      }
      profiles.push(p)
    }
  }
  profiles
}

///|
/// Preserve profile positions in the result, including excluded records.
pub fn analyze(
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

///|
/// Decode each CDF input once. Finish validation, conversion and pairing
/// before emitting the first JSON line. The host owns file and atlas I/O.
/// A surface bearing also requests science output. With no explicit path,
/// use a vertical window of 10..1000 m and a 2° ray angle from horizontal.
pub fn run(
  count : Int32,
  read : (Int32) -> Bytes,
  atlas : @salinity.Atlas?,
  levels~ : Bool,
  compare~ : Bool,
  requested~ : Array[String]? = None,
  science~ : Settings? = None,
  bearing_deg~ : Double? = None,
  emit~ : (String) -> Unit,
) -> Unit raise {
  let science = select_path(science, bearing_deg)
  let compare = compare || requested is Some([_, ..])
  let grid = depths(requested)
  if compare && atlas is None {
    raise Invalid("Comparisons require a salinity atlas.")
  }
  if science is Some(s) && (!valid(s) || atlas is None) {
    raise Invalid(
      "Science output requires valid path settings and a salinity atlas.",
    )
  }
  let rows = load(count, read)
  let casts : Array[@changes.Cast?] = match atlas {
    None => Array::make(rows.length(), None)
    Some(table) => analyze(rows, table)
  }
  let pairs = if compare { comparisons(casts, grid) } else { [] }
  emit_profiles(rows, casts, science, bearing_deg, levels, emit)
  for pair in pairs {
    emit(pair_row(pair).stringify())
    for change in pair.depths {
      emit(difference(pair, change).stringify())
    }
  }
}

///|
/// Preserve the converted casts alongside their profile, science and
/// projection reports so section analyses use the same samples.
pub fn survey(
  files : Array[Bytes],
  atlas : @salinity.Atlas,
  path : String,
  heading : String,
  levels : Bool,
) -> (Array[@reader.Profile], Array[@changes.Cast?], Array[String]) raise {
  let science = settings(path)
  let angle = bearing(heading)
  let rows = load(files.length(), i => files[i])
  let casts = analyze(rows, atlas)
  let output = []
  emit_profiles(rows, casts, Some(science), Some(angle), levels, s => {
    output.push(s)
  })
  (rows, casts, output)
}

///|
fn emit_profiles(
  rows : Array[@reader.Profile],
  casts : Array[@changes.Cast?],
  science : Settings?,
  bearing_deg : Double?,
  levels : Bool,
  emit : (String) -> Unit,
) -> Unit raise {
  let summaries : Array[Prepared?] = []
  for i, p in rows {
    if science is Some(s) && casts[i] is Some(c) {
      summaries.push(Some(prepare(p, c, s, bearing_deg)))
    } else {
      summaries.push(None)
    }
  }
  for i, p in rows {
    report(p, levels, casts[i], emit)
    if summaries[i] is Some(row) {
      emit(row.science.stringify())
      if row.projection is Some(projection) {
        emit_projection(p, projection, emit)
      }
    }
  }
}
