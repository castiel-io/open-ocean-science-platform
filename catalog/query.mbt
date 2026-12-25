///|
/// The CLI and browser accept the same query keys. Reject unknown keys
/// to avoid silently running a broader search after a typo.
pub fn from_options(options : Map[String, String]) -> Scanner raise {
  for key, _ in options {
    match key {
      "box"
      | "near"
      | "order"
      | "wmo"
      | "cycle"
      | "direction"
      | "start"
      | "end"
      | "changed-from"
      | "changed-to"
      | "track"
      | "limit" => ()
      _ => fail("unsupported query option")
    }
  }
  fn integer(name : String) -> Int32? raise {
    guard options.get(name) is Some(text) else { return None }
    guard text.length() <= 9 else { fail("integer too long") }
    Some(decimal(@utf8.encode(text)))
  }
  let box = match options.get("box") {
    Some(v) => Some(@profiles.box(v))
    None => None
  }
  let near = match options.get("near") {
    Some(v) => Some(@profiles.near(v))
    None => None
  }
  let track = match options.get("track") {
    None => false
    Some("1") if options.contains("wmo") &&
      !options.contains("limit") &&
      !options.contains("order") => true
    _ =>
      fail("Track queries require track=1 and one WMO, without limit or order.")
  }
  let scanner = Scanner::new(
    box~,
    near~,
    order=options.get("order").unwrap_or("time"),
    wmo=options.get("wmo"),
    cycle=integer("cycle"),
    direction=if track && !options.contains("direction") {
      Some("A")
    } else {
      options.get("direction")
    },
    start=options.get("start"),
    end=options.get("end"),
    changed_from=options.get("changed-from"),
    changed_to=options.get("changed-to"),
    limit=if track { 100000 } else { integer("limit").unwrap_or(100) },
  )
  scanner.track = track
  scanner
}

///|
fn point(value : Double?) -> Json {
  match value {
    Some(v) => Json(v)
    None => Json::null()
  }
}

///|
fn entry(row : Entry) -> Json {
  {
    "kind": "entry",
    "file": Json(row.file),
    "wmo": Json(row.wmo),
    "cycle": Json(row.cycle),
    "mode": Json(row.mode),
    "direction": Json(row.direction),
    "observed": match row.observed {
      Some(s) => Json(s)
      None => Json::null()
    },
    "updated": Json(row.updated),
    "lat": point(row.lat),
    "lon": point(row.lon),
    "wrapped": Json(row.wrapped),
    "distance_km": point(row.distance_km),
  }
}

///|
/// Always emit counts, including when the lookup has no matches.
pub fn ResultSet::report(self : ResultSet, emit : (String) -> Unit) -> Unit {
  if self.track {
    return self.report_track(emit)
  }
  let summary : Map[String, Json] = {
    "kind": "catalog",
    "scanned": Json(self.scanned),
    "matched": Json(self.matched),
    "returned": Json(self.rows.length()),
  }
  if self.nearest {
    summary["order"] = Json("distance")
    summary["truncated"] = Json(self.matched > self.rows.length())
  }
  emit(Json::object(summary).stringify())
  for r in self.rows {
    emit(entry(r).stringify())
  }
}
