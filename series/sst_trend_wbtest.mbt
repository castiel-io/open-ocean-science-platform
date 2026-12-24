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
