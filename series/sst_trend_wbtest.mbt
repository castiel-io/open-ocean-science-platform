///|
test "decadal change retains gaps and refuses two-point trends" {
  assert_true(
    decadal([Some(2), None, Some(4), Some(5)], 2003)
    is { "years": Number(3, ..), "per_decade": Number(10, ..), .. },
  )
  assert_true(
    decadal([None, Some(0), Some(9)], 2000)
    is { "first_year": Number(2001, ..), "per_decade": Null, .. },
  )
  assert_true(
    decadal([None], 2000)
    is { "mean": Null, "per_decade": Null, "last_year": Null, .. },
  )
}

///|
test "season means require all three months and include the preceding December" {
  let x = [Some(1.0), Some(3.0), Some(5.0), None]
  assert_eq(period_mean(x, -1, 3), None)
  assert_eq(period_mean(x, 0, 3), Some(3.0))
  assert_eq(period_mean(x, 1, 3), None)
  assert_eq(month_days(2000, 1), 29)
  assert_eq(month_days(2100, 1), 28)
  assert_eq(month_days(2024, 2), 31)
}

///|
test "monthly SST accepts exactly 80 percent of a 30-day month" {
  fn digits2(i : Int32) -> String {
    if i < 10 {
      "0\{i}"
    } else {
      i.to_string()
    }
  }
  let baseline = ["date,sst_c"]
  for y in 1991..<2021 {
    for m in 1..<13 {
      for d in 1..<(month_days(y, m - 1) + 1) {
        baseline.push("\{y}-\{digits2(m)}-\{digits2(d)},20")
      }
    }
  }
  let history = baseline.join("\n")
  let april = ["date,sst_c"]
  for d in 1..<25 {
    april.push("2021-04-\{digits2(d)},24")
    if d == 23 || d == 24 {
      let year = sst_trend(history, april.join("\n"), true)[1]
      guard field(year, "monthly_c") is Array(months) else {
        fail("Missing monthly anomalies.")
      }
      if d == 24 {
        assert_true(months[3] is Number(4, ..))
      } else {
        assert_true(months[3] is Null)
      }
    }
  }
}
