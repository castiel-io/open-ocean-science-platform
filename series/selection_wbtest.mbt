///|
test "an added six-hour constituent selects twelve terms without looking ahead" {
  let cycle = [1.0, 0.5, -0.5, -1.0, -0.5, 0.5]
  let rows : Array[Hour] = Array::makei(2952, fn(i) {
    { utc: "", tick: i + 100, level: Some(cycle[i % 6]), }
  })
  let r = selection_windows("S", rows, true)
  guard r[0]
    is {
      "windows": Number(2, ..),
      "selected12": Number(2, ..),
      "adjacent_selections": Number(1, ..),
      "switches": Number(0, ..),
      "errors": { "hours": Number(1344, ..), "rmse_m": Number(v, ..), .. },
      ..
    } else {
    fail("summary")
  }
  assert_true(v < 1.0e-9)
  assert_true(
    r[2]
    is {
      "start_offset_hours": Number(672, ..),
      "weeks": Array([{ "test_offset_hours": Number(2280, ..), .. }, ..]),
      ..
    },
  )
}

///|
test "near ties favor seven terms, held-out offsets and missing hours do not alter the choice" {
  let rows : Array[Hour] = []
  for i in 0..<2287 {
    if i >= 1608 && i < 1641 {
      continue
    }
    let level = if i >= 1776 && i < 1810 {
      None
    } else if i >= 1608 && i < 1776 {
      Some(4.0)
    } else {
      Some(1.0)
    }
    rows.push({ utc: "", tick: i, level, })
  }
  let r = selection_windows("S", rows, true)
  guard r[0]
    is {
      "selected7": Number(1, ..),
      "scored_weeks": Number(3, ..),
      "tail_hours": Number(7, ..),
      "errors": { "hours": Number(471, ..), "rmse_m": Number(x, ..), .. },
      ..
    } else {
    fail("summary")
  }
  assert_true((x - (9.0 * 135 / 471).sqrt()).abs() < 1.0e-10)
  guard r[1]
    is {
      "selected_terms": Number(7, ..),
      "validation_rmse7_m": Number(y, ..),
      "weeks": Array(
        [
          {
            "observed": Number(135, ..),
            "errors": { "bias_m": Number(bias, ..), .. },
            ..
          },
          { "status": String("test_coverage"), "errors": Null, .. },
          ..,
        ],
      ),
      ..
    } else {
    fail("weeks")
  }
  assert_true(y < 1.0e-9 && (bias + 3).abs() < 1.0e-9)
}

///|
test "training and validation coverage are independent with strict temporal boundaries" {
  fn rows(m : Int32, n : Int32) -> Array[Hour] {
    Array::makei(2280, fn(i) {
      let level = if (i >= m && i < 1440) || (i >= 1440 + n && i < 1608) {
        None
      } else {
        Some(2.0)
      }
      { tick: i, utc: "", level, }
    })
  }
  let a = selection_windows("S", rows(1151, 168), true)
  assert_true(
    a[1]
    is {
      "model_status": String("training_coverage"),
      "selected_terms": Null,
      "errors": Null,
      ..
    },
  )
  let b = selection_windows("S", rows(1440, 134), true)
  assert_true(
    b[1]
    is {
      "model_status": String("validation_coverage"),
      "selected_terms": Null,
      "errors": Null,
      ..
    },
  )
  let c = selection_windows("S", rows(1152, 135), false)
  assert_true(
    c is [{ "refitted": Number(1, ..), "complete_windows": Number(1, ..), .. }],
  )
}

///|
test "elapsed UTC time, sparse coverage and malformed hourly data are handled separately" {
  let t =
    #|{"metadata":{"id":"ABC"},"data":[
    #|{"t":"2024-01-01 00:00","v":"1.2","f":"0,0"},
    #|{"t":"2024-04-04 23:00","v":"2.2","f":"1,0"}]}
  let r = select_terms(t, true)
  assert_true(
    r[0]
    is {
      "station": String("ABC"),
      "windows": Number(1, ..),
      "errors": Null,
      "scored_weeks": Number(0, ..),
      ..
    },
  )
  assert_true(
    r[1]
    is {
      "training": Number(1, ..),
      "selected_terms": Null,
      "weeks": Array([{ "status": String("no_model"), .. }, ..]),
      ..
    },
  )
  rejects(() => ignore(select_terms("{}", false)))
  rejects(() => {
    ignore(selection_windows("S", [{ tick: 0, utc: "", level: None, }], true))
  })
}
