///|
test "residual statistics keep the first tied hour and break at UTC gaps" {
  let stats = Residual::new()
  assert_eq(stats.report(), Json::null())
  let hours = [
    "2000-02-29 23:00", "2000-03-01 00:00", "2000-03-01 02:00", "2000-03-01 03:00",
  ]
  for i, utc in hours {
    stats.add(
      { utc, tick: minute(utc) / 60, level: None, },
      [2.0, 1.0, -2.0, -1.0][i],
    )
    if i == 0 {
      assert_true(
        stats.report()
        is { "max_hourly_change": Null, "std_m": Number(0, ..), .. },
      )
    }
  }
  let report = stats.report()
  assert_eq(field(report, "hourly_pairs"), Json(2))
  assert_eq(field(report, "max_hourly_change"), {
    "from_utc": Json(hours[0]),
    "to_utc": Json(hours[1]),
    "change_m": Json(-1),
  })
  assert_eq(field(report, "min_utc"), Json(hours[2]))
  assert_eq(field(report, "max_utc"), Json(hours[0]))
  guard field(report, "std_m") is Number(sd, ..) else { fail("No spread.") }
  assert_true((sd - 2.5.sqrt()).abs() < 1.0e-12)
}

///|
test "both residuals use observed minus prediction on the same valid hours" {
  let obs : Array[Json] = []
  let predictions : Array[Json] = []
  for d in 1..<31 {
    let day = if d < 10 { "0\{d}" } else { "\{d}" }
    for h in 0..<24 {
      let hour = if h < 10 { "0\{h}" } else { "\{h}" }
      let utc = "2024-01-\{day} \{hour}:00"
      if d == 30 {
        if h == 8 {
          break
        }
        predictions.push({ "t": Json(utc), "v": "1" })
        if h == 3 {
          continue
        }
        obs.push({
          "t": Json(utc),
          "v": Json(["3", "2", "17", "", "-2", "-2", "-1", ""][h]),
          "f": if h == 2 {
            "0,1"
          } else {
            "0,0"
          },
        })
      } else {
        obs.push({ "t": Json(utc), "v": "0", "f": "0,0" })
      }
    }
  }
  let a : Json = { "metadata": { "id": "1234567" }, "data": Json::array(obs) }
  let b : Json = { "predictions": Json::array(predictions) }
  let input = [a.stringify(), b.stringify()]
  let rows = analyze("tides", input, true)
  assert_eq(rows.length(), 9)
  assert_eq(analyze("tides", input, false), [rows[0]])
  assert_eq(field(rows[1], "official_residual_m"), Json(2))
  assert_eq(field(rows[1], "model_residual_m"), Json(3))
  for i in [3, 4, 8] {
    assert_eq(field(rows[i], "official_residual_m"), Json::null())
    assert_eq(field(rows[i], "model_residual_m"), Json::null())
  }
  let residual = field(rows[0], "residual")
  assert_true(
    residual
    is { "valid_hours": Number(5, ..), "missing_hours": Number(3, ..), .. },
  )
  for key in ["official", "model"] {
    let r = field(residual, key)
    guard field(r, "mean_m") is Number(x, ..) &&
      field(field(rows[0], key), "bias_m") is Number(y, ..) else {
      fail("Missing mean.")
    }
    assert_true((x + y).abs() < 1.0e-12)
    assert_eq(field(r, "min_utc"), Json("2024-01-30 04:00"))
    assert_eq(field(r, "max_utc"), Json("2024-01-30 00:00"))
    assert_eq(field(r, "hourly_pairs"), Json(3))
    assert_eq(field(field(r, "max_hourly_change"), "change_m"), Json(-1))
  }
}
