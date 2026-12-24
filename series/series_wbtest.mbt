///|
fn rejects(action : () -> Unit raise) -> Unit raise {
  let failed = try {
    action()
    false
  } catch {
    _ => true
  }
  assert_true(failed)
}

///|
test "calendar gaps and invalid timestamps" {
  assert_eq(minute("2000-03-01 00:00") - minute("2000-02-28 23:00"), 1500)
  assert_eq(minute("2100-03-01 00:00") - minute("2100-02-28 23:00"), 60)
  for
    s in [
      "2001-02-29 12:00", "2000-13-01 00:00", "2000-01-01 24:00", "2000-01-01 01:60",
    ] {
    rejects(() => ignore(minute(s)))
  }
}

///|
test "hourly tide fit skips flagged records and never fits the prediction window" {
  let obs : Array[Json] = []
  let predictions : Array[Json] = []
  for d in 1..<31 {
    let day = if d < 10 { "0\{d}" } else { "\{d}" }
    for h in 0..<24 {
      if d == 30 && h > 1 {
        break
      }
      let hour = if h < 10 { "0\{h}" } else { "\{h}" }
      let timestamp = "2001-01-\{day} \{hour}:00"
      let flagged = (d == 1 || d == 30) && h == 1
      let value = if flagged { "70" } else if d == 30 { "2" } else { "1" }
      obs.push({
        "t": Json(timestamp),
        "v": Json(value),
        "f": if flagged {
          "1,0"
        } else {
          "0,0"
        },
      })
      if d == 30 {
        predictions.push({ "t": Json(timestamp), "v": "1.9" })
      }
    }
  }
  let a : Json = { "metadata": { "id": "1234567" }, "data": Json::array(obs) }
  let b : Json = { "predictions": Json::array(predictions) }
  let input = [a.stringify(), b.stringify()]
  let rows = analyze("tides", input, true)
  assert_eq(rows.length(), 3)
  assert_eq(field(rows[0], "training"), Json(695))
  assert_eq(field(rows[0], "evaluated"), Json(1))
  assert_eq(field(rows[2], "observed_m"), Json::null())
  guard field(rows[1], "model_m") is Number(y, ..) else {
    fail("No prediction.")
  }
  assert_true((y - 1).abs() < 1.0e-10)
  assert_eq(analyze("tides", input, false), [rows[0]])
  rejects(() => ignore(analyze("tides", [input[1], input[0]], false)))
}

///|
test "ambiguous tide inputs fail" {
  let good = "{\"t\":\"2001-01-02 00:00\",\"v\":\"1\",\"f\":\"0,0\"}"
  for
    bad in [
      good.replace(old="00:00", new="00:30"),
      good.replace(old="0,0", new="2,0"),
      good.replace(old="\"1\"", new="\"NaN\""),
      good + "," + good,
    ] {
    let doc = @json.parse("{\"data\":[\{bad}]}")
    rejects(() => ignore(hourly(doc, true)))
  }
  let bad = @json.parse(
    "{\"predictions\":[\{good},\{good.replace(old="00:00",new="02:00")}]}",
  )
  rejects(() => ignore(hourly(bad, false)))
}

///|
fn buoy_header() -> String {
  "#YY MM DD hh mm WDIR WSPD GST WVHT DPD APD MWD PRES ATMP WTMP DEWP VIS TIDE\n" +
  "#yr mo dy hr mn degT m/s m/s m sec sec degT hPa degC degC degC mi ft\n"
}

///|
test "significant height and wave periods have independent missing flags" {
  let a = "2000 02 29 00 00 1 1 1 0.50 99.00 3.00 999 1 1 1 1 1 1"
  let b = "2000 02 29 01 00 1 1 1 99.00 5.00 99.00 275 1 1 1 1 1 1"
  let s = buoy_header() + a + "\r\n" + b
  let rows = analyze("waves", [s], true)
  assert_eq(field(rows[1], "wvht_m"), Json(0.5))
  assert_eq(field(rows[1], "dpd_s"), Json::null())
  assert_eq(field(rows[1], "mwd_deg"), Json::null())
  assert_eq(field(rows[2], "wvht_m"), Json::null())
  assert_eq(field(rows[2], "dpd_s"), Json(5))
  assert_eq(field(field(rows[0], "apd_s"), "count"), Json(1))
  assert_eq(analyze("waves", [s], false), [rows[0]])
  for
    bad in [
      s + "\n" + a,
      s + " 0",
      s.replace(old="275", new="361"),
      s.replace(old="sec", new="min"),
      s.replace(old="0.50", new="-1"),
    ] {
    rejects(() => ignore(analyze("waves", [bad], false)))
  }
}

///|
test "regular wave cases stay separate from observations" {
  let h = "period_s,depth_m,height_m\n"
  let rows = analyze("waves", [h + "10,200,0.1\n10,2,0.1"], true)
  assert_eq(field(rows[1], "regime"), Json("deep"))
  assert_eq(field(rows[2], "regime"), Json("shallow"))
  for bad in ["", "10,10,5", "10,10,NaN", "1,0,0", "10,10,1,0"] {
    rejects(() => ignore(analyze("waves", [h + bad], true)))
  }
}

///|
fn page(relative : Bool, cells : String) -> String {
  let title = if relative { "Example (RONI)" } else { "Example - ONI" }
  let columns = seasons.map(x => "<th>\{x}</th>").join("")
  let data = cells
    .split(",")
    .map(x => "<td><span>\{x}</span></td>")
    .to_array()
    .join("")
  "<title>\{title}</title>ERSSTv6<table><tr><th>Year</th>\{columns}</tr><tr><td>1950</td>\{data}</table>"
}

///|
test "published rows are aligned by center month and use the inclusive threshold" {
  let a = page(false, "0.5,0.6,0.5,0.7,0.5,0.1")
  let b = page(true, "-0.5,-0.5,-0.5,-0.5,0.0,0.1")
  let rows = analyze("enso", [a, b], true)
  assert_eq(rows.length(), 7)
  assert_eq(field(rows[0], "different"), Json(5))
  assert_eq(field(rows[1], "oni_phase"), Json("warm"))
  assert_eq(field(rows[1], "roni_phase"), Json("unmarked"))
  assert_eq(field(rows[6], "center_month"), Json("1950-06"))
  assert_eq(field(rows[6], "season"), Json("MJJ"))
  assert_eq(analyze("enso", [a, b], false), [rows[0]])
  for
    bad in [
      [b, a],
      [a, page(true, "0.1")],
      [a.replace(old="1950", new="1951"), b],
      [a.replace(old="0.6", new="0.66"), b],
      [a.replace(old="FMA", new="MAM"), b],
      [a.replace(old="</table>", new=""), b],
    ] {
    rejects(() => ignore(analyze("enso", bad, true)))
  }
}

///|
test "reject unknown kinds and malformed batches" {
  rejects(() => ignore(analyze("other", ["123"], false)))
  rejects(() => ignore(analyze("waves", [], false)))
  rejects(() => ignore(analyze("tides", ["{}"], true)))
  rejects(() => ignore(analyze("enso", ["", ""], true)))
}
