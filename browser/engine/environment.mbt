///|
/// Use the same UTF-8 decoder and scientific kernels as the file commands.
#export_name("runSeries")
pub fn run_series(
  kind : String,
  files : FixedArray[Bytes],
  detail : Bool,
  emit : (String) -> Unit,
) -> String {
  let texts = []
  for data in files {
    let text = @utf8.decode(data) catch { _ => return "Expected UTF-8 text." }
    texts.push(text)
  }
  let rows = @series.analyze(kind, texts, detail) catch {
    _ =>
      return "Invalid series data. Check format, file order and time coverage."
  }
  for row in rows {
    emit(row.stringify())
  }
  ""
}

///|
/// The host uses empty byte arrays only for omitted auxiliary inputs.
#export_name("runTerrain")
pub fn run_terrain(
  file : Bytes,
  shape : Bytes,
  samples : Bytes,
  emit : (String) -> Unit,
) -> String {
  let coast = if shape.is_empty() {
    None
  } else {
    Some(@terrain.shapefile(shape)) catch {
      _ => return "Invalid coastline file."
    }
  }
  let etopo = if samples.is_empty() {
    None
  } else {
    Some(@utf8.decode(samples)) catch {
      _ => return "Expected UTF-8 ETOPO1 JSON."
    }
  }
  let row = @terrain.profile(file, coast~, etopo~) catch {
    @terrain.Invalid(message) => return message
    _ => return "Invalid terrain data."
  }
  emit(row.stringify())
  ""
}
