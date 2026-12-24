///|
let seasons : Array[String] = [
  "DJF", "JFM", "FMA", "MAM", "AMJ", "MJJ", "JJA", "JAS", "ASO", "SON", "OND", "NDJ",
]

///|
/// Extract the first text fragment per cell, omitting tooltip descriptions.
/// The CPC pages may close a row implicitly at the next row or table end.
fn cells(row : StringView) -> Array[StringView] {
  let values : Array[StringView] = []
  let mut active = false
  for token in row.split("<") {
    guard token.split_once(">") is Some((tag, body)) else { continue }
    if tag == "/tr" || tag == "/tbody" || tag == "/table" {
      break
    }
    if tag == "td" ||
      tag.has_prefix("td ") ||
      tag == "th" ||
      tag.has_prefix("th ") {
      values.push("")
      active = true
    } else if tag.has_prefix("/td") || tag.has_prefix("/th") {
      active = false
    }
    let value = body.trim()
    if active && !value.is_empty() {
      values[values.length() - 1] = value
      active = false
    }
  }
  values
}

///|
/// The archived CPC v6 layout supplies complete years starting at 1950,
/// except that the final row can end at the last available center month.
/// Parse text only. Do not execute scripts or infer phases from CSS colors.
fn published(page : String, relative : Bool) -> Array[Int32?] raise {
  let html = page.to_lower()
  guard html.split_once("<title>") is Some((_, rest)) &&
    rest.split_once("</title>") is Some((title, _)) &&
    html.contains("ersstv6") &&
    (if relative {
      title.trim().has_suffix("(roni)")
    } else {
      title.trim().has_suffix("- oni")
    }) else {
    fail("Expected CPC ONI v6, then RONI v6 pages.")
  }
  let result : Array[Int32?] = []
  let mut header = false
  let mut year = 1950
  for raw in html.split("<tr") {
    let values = cells(raw)
    if values.is_empty() {
      guard !header else { fail("Missing CPC year row.") }
      continue
    }
    let first = values[0]
    if first == "year" {
      guard values.length() == 13 else {
        fail("Expected twelve season columns.")
      }
      for j, label in seasons {
        guard values[j + 1] == label.to_lower()[:] else {
          fail("Unexpected season order.")
        }
      }
      header = true
      continue
    }
    if !header {
      continue
    }
    guard first.length() == 4 &&
      digits(first) == year &&
      year <= 3000 &&
      result.length() % 12 == 0 &&
      values.length() >= 2 &&
      values.length() <= 13 else {
      fail("Expected consecutive CPC year rows.")
    }
    for i in 1..<values.length() {
      let token = values[i]
      guard token.split_once(".") is Some((_, fraction)) &&
        fraction.length() == 1 else {
        fail("Expected a published season anomaly in tenths.")
      }
      let value = decimal(token)
      guard value.abs() <= 10 else { fail("Out-of-range climate anomaly.") }
      result.push(Some((value * 10).round().to_int()))
    }
    year += 1
    if raw.contains("</table>") {
      header = false
    }
  }
  guard !header && !result.is_empty() else {
    fail("Missing or incomplete seasonal table.")
  }
  result
}

///|
fn center(i : Int32) -> String {
  let month = i % 12 + 1
  let m = if month < 10 { "0\{month}" } else { "\{month}" }
  "\{1950+i/12}-\{m}"
}

///|
fn label(phase : @climate.Phase) -> String {
  match phase {
    Warm => "warm"
    Cold => "cold"
    Unmarked => "unmarked"
    Missing => "missing"
  }
}

///|
fn counts(phases : Array[@climate.Phase]) -> Json {
  let mut warm = 0
  let mut cold = 0
  let mut warm_runs = 0
  let mut cold_runs = 0
  for i, phase in phases {
    let start = i == 0 || phases[i - 1] != phase
    if phase == Warm {
      warm += 1
      if start {
        warm_runs += 1
      }
    } else if phase == Cold {
      cold += 1
      if start {
        cold_runs += 1
      }
    }
  }
  {
    "warm": Json(warm),
    "cold": Json(cold),
    "unmarked": Json(phases.length() - warm - cold),
    "warm_episodes": Json(warm_runs),
    "cold_episodes": Json(cold_runs),
  }
}

///|
fn season_records(
  oni : String,
  roni : String,
  detail : Bool,
) -> Array[Json] raise {
  let a = published(oni, false)
  let b = published(roni, true)
  guard a.length() == b.length() else {
    fail("The CPC pages cover different seasons.")
  }
  let x = @climate.classify(a)
  let y = @climate.classify(b)
  let rows = [Json::null()]
  let mut same = 0
  for i in 0..<a.length() {
    if x[i] == y[i] {
      same += 1
    }
    if detail {
      guard a[i] is Some(av) && b[i] is Some(bv) else {
        fail("Missing season value.")
      }
      rows.push({
        "kind": "season",
        "center_month": Json(center(i)),
        "season": Json(seasons[i % 12]),
        "oni_c": Json(av.to_double() / 10),
        "roni_c": Json(bv.to_double() / 10),
        "oni_phase": Json(label(x[i])),
        "roni_phase": Json(label(y[i])),
      })
    }
  }
  rows[0] = {
    "kind": "enso",
    "start": Json(center(0)),
    "end": Json(center(a.length() - 1)),
    "count": Json(a.length()),
    "same": Json(same),
    "different": Json(a.length() - same),
    "oni": counts(x),
    "roni": counts(y),
  }
  rows
}
