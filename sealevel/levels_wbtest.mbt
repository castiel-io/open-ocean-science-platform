///|
fn rejects(action : () -> Unit raise) -> Unit raise {
  let rejected = try {
    action()
    false
  } catch {
    _ => true
  }
  assert_true(rejected)
}

///|
test "overlap is averaged once and empty cells do not become zero" {
  let rows = parse(
    "#title = mean sea level anomaly global ocean (Annual signals removed)\r\n" +
    "year,TOPEX/Poseidon,Jason-1,Jason-2,Jason-3,Sentinel-6MF\r\n" +
    "2000.25,-1,3,,,\r\n2001,,,,,\r\n2002,,,,,-2.3\r\n",
  )
  assert_eq(rows.length(), 3)
  assert_eq(rows[0].level_mm, Some(1.0))
  assert_eq(rows[1].level_mm, None)
  assert_eq(rows[2].level_mm, Some(-2.3))
  assert_eq(parse("decimal_year,gmsl_mm\n2020,0")[0].level_mm, Some(0.0))
}

///|
test "equal annual bins remove dense sampling bias and preserve whole missing years" {
  let p : Array[Epoch] = []
  for i in 0..<14 {
    if i == 6 {
      continue
    }
    let y = i.to_double()
    for b in 0..<12 {
      let t = 2000.0 + y + (b.to_double() + 0.5) / 12
      let level_mm = Some(y * y + 3 * y + b.to_double() - 5.5)
      p.push({ decimal_year: t, level_mm, })
      if b == 0 {
        p.push({ decimal_year: t + 0.001, level_mm, })
      }
    }
  }
  let rows = estimate(p, first=2000, last=2001, detail=true)
  assert_eq(rows.length(), 15)
  assert_true(
    rows[7] is { "covered_bins": Number(0, ..), "level_mm": Null, .. },
  )
  assert_true(
    rows[1]
    is { "anomaly_mm": Number(-2, ..), "valid_epochs": Number(13, ..), .. },
  )
  guard rows[0]
    is {
      "complete_years": Number(13, ..),
      "quadratic_acceleration_mm_per_year2": Number(q, ..),
      ..
    } else {
    fail("Missing fit.")
  }
  assert_true((q - 2).abs() < 1.0e-10)
  rejects(() => ignore(estimate(p, first=2000, last=2006)))
}

///|
test "incomplete bins leave nulls and short series suppress slopes" {
  let p : Array[Epoch] = Array::makei(36, fn(i) {
    {
      decimal_year: 2020.0 + (i.to_double() + 0.5) / 12,
      level_mm: if i == 17 {
        None
      } else {
        Some(2.0)
      },
    }
  })
  let rows = estimate(p, first=2020, last=2020, detail=true)
  assert_true(
    rows[0]
    is {
      "linear_mm_per_year": Null,
      "quadratic_acceleration_mm_per_year2": Null,
      "change_mm": Number(0, ..),
      ..
    },
  )
  assert_true(
    rows[2] is { "covered_bins": Number(11, ..), "anomaly_mm": Null, .. },
  )
  rejects(() => ignore(estimate(p, first=2020, last=2021)))
  rejects(() => ignore(estimate(p, first=2019, last=2020)))
  rejects(() => ignore(estimate(p, first=2021, last=2020)))
}

///|
test "reject ambiguous formats, wrong units, duplicate times and invalid typed input" {
  for
    row in [
      "", "2020,1.2.3", "2020,1,2", "2020,NaN", "2020,9999", "2020,1\n2020,2", "2020,2\n2019,0",
      "2020.,2",
    ] {
    rejects(() => ignore(parse("decimal_year,gmsl_mm\n" + row)))
  }
  rejects(() => ignore(parse("year,gmsl_m\n2020,0.05")))
  rejects(() => ignore(estimate([])))
  rejects(() => {
    ignore(estimate([{ decimal_year: 1993, level_mm: Some(-9999), }]))
  })
}

///|
test "linear fit accounts for gaps and has independent coverage from curvature" {
  let (trend, curve) = fit([1993, 1995, 2003], [0, 5, 25])
  guard trend is Number(v, ..) else { fail("Expected slope.") }
  assert_true((v - 2.5).abs() < 1.0e-12)
  assert_eq(curve, Json::null())
}
