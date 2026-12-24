///|
test "UTC elapsed seconds respect month ends, leap days and century rules" {
  assert_eq(instant("20000301000000") - instant("20000228235959"), 86401.0)
  assert_eq(instant("19000301000000") - instant("19000228235959"), 1.0)
  assert_eq(instant("19700101000000") - instant("19691231235959"), 1.0)
}

///|
test "one ascent series unwraps a seam and never bridges unavailable or ambiguous cycles" {
  let bytes = @utf8.encode(
    [
      columns,
      example("002", "20240301000000", "0,-179"),
      example("001", "20240228235959", "0,179"),
      example("001D", "20240228235959", "0,20"),
      example("003", "20240301000000", "0,179"),
      example("004", "20240302000000", ","),
      example("005", "20240303000000", "0,177"),
      example("007", "20240305000000", "0,176"),
      example("008", "20240306000000", "0,175"),
      example("008", "20240307000000", "0,174"),
      example("009", "", "0,174"),
    ].join("\n"),
  )
  let source = from_options({ "track": "1", "wmo": "12345" })
  source.push(bytes)
  let lines = []
  source.finish().report(s => lines.push(s))
  assert_eq(lines.length(), 10)
  assert_true(
    lines[1].contains("\"elapsed_s\":86401") &&
    lines[1].contains("\"unwrapped_lon\":181"),
  )
  for
    i, status in [
      "start", "linked", "time_tie", "missing_position", "start", "cycle_gap", "duplicate_cycle",
      "duplicate_cycle", "missing_time",
    ] {
    assert_true(lines[i].contains("\"status\":\"\{status}\""))
  }
  assert_true(
    lines[9].contains("\"links\":1") && lines[9].contains("\"runs\":4"),
  )
}

///|
test "track output cannot mix floats or silently truncate an itinerary" {
  for
    options in [
      { "track": "1" },
      { "wmo": "12345", "track": "1", "limit": "10" },
      { "wmo": "12345", "track": "0" },
    ] {
    assert_true((Some(from_options(options)) catch { _ => None }) is None)
  }
}
