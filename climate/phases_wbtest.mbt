///|
test "a fifth qualifying season marks the preceding four" {
  let actual = classify(parse_seasons("0.4,0.5,0.5,0.6,1.2,0.5,0.7,0.2"))
  assert_true(
    actual == [Unmarked, Warm, Warm, Warm, Warm, Warm, Warm, Unmarked],
  )
}

///|
test "a gap breaks persistence even at the cold threshold" {
  let actual = classify(
    parse_seasons("-0.6,-0.6,-0.5,-0.8,NA,-0.5,-0.5,-0.5,-0.5,-0.5"),
  )
  assert_true(
    actual ==
    [
      Unmarked,
      Unmarked,
      Unmarked,
      Unmarked,
      Missing,
      Cold,
      Cold,
      Cold,
      Cold,
      Cold,
    ],
  )
}

///|
test "phase changes reset the counter" {
  let actual = classify([
    Some(6),
    Some(6),
    Some(6),
    Some(-6),
    Some(-6),
    Some(-6),
  ])
  assert_true(actual == Array::make(6, Unmarked))
  assert_eq(classify([]).length(), 0)
}

///|
test "missing or malformed slots may not silently collapse the time axis" {
  for text in ["0.5,,0.7", "0.49", "NaN", "99.9", ""] {
    let bad = try {
      ignore(parse_seasons(text))
      false
    } catch {
      _ => true
    }
    assert_true(bad)
  }
}
