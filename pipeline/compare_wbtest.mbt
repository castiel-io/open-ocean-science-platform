///|
test "depths preserve input order and reject empty, invalid or duplicate items" {
  assert_eq(depths(None).length(), 13)
  assert_eq(depths(Some(["1000,50.5,0"])), [1000.0, 50.5, 0])
  for text in ["", "1,", "1,,2", "a", "-1", "1,1.0", "NaN", "Infinity", "1e999"] {
    let invalid = try {
      ignore(depths(Some([text])))
      false
    } catch {
      _ => true
    }
    assert_true(invalid)
  }
}

///|
test "reporting keeps sign, time quality, missing diagnostics and coverage" {
  fn cast(n : Int32, t : Double) -> @changes.Cast {
    let section = @seawater.Section::new(
      [
        { level: 0, p_dbar: 0, sa_g_kg: 35, ct_c: t, },
        { level: 1, p_dbar: 20, sa_g_kg: 35, ct_c: t, },
        { level: 3, p_dbar: 40, sa_g_kg: 35, ct_c: t, },
      ],
      0,
    ).unwrap()
    {
      wmo: "1234567",
      cycle: n,
      profile: 0,
      direction: "A",
      primary: true,
      time_qc: 8,
      lon: 90,
      lat: 0,
      section,
    }
  }
  let a = cast(1, 15)
  let b = cast(2, 12)
  let pairs = comparisons([Some(b), None, Some(a)], [0, 10, 25, 50])
  assert_eq(pairs.length(), 1)
  let p = pairs[0]
  assert_true(
    pair_row(p) is { "first_qc": Number(8, ..), "heat_delta_j_m2": Null, .. },
  )
  assert_true(
    difference(p, p.depths[0])
    is { "method_a": String("sample"), "ct_c": Number(-3, ..), .. },
  )
  assert_true(
    difference(p, p.depths[1]) is { "method_b": String("linear"), .. },
  )
  assert_true(
    difference(p, p.depths[2])
    is { "method_a": String("gap"), "ct_c": Null, .. },
  )
  assert_true(
    difference(p, p.depths[3])
    is { "method_b": String("outside"), "speed_m_s": Null, .. },
  )
  assert_true(comparisons([None, Some(a)], [10]).is_empty())
  let bad = try {
    ignore(comparisons([Some(a), Some(a)], [10]))
    false
  } catch {
    _ => true
  }
  assert_true(bad)
}
