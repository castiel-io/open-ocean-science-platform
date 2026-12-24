///|
test "excluded locations and invalid time do not leak fill values into JSON" {
  assert_eq(bounded(99999, 90), Json::null())
  assert_eq(bounded(0.0 / 0.0, 180), Json::null())
  assert_eq(bounded(999999, 99999), Json::null())
  assert_eq(bounded(-180, 180), Json(-180.0))
}

///|
test "rejected slots remain separate from accepted levels" {
  let p : @reader.Profile = {
    wmo: "1234567",
    cycle: 1,
    index: 0,
    mode: "D",
    direction: "A",
    scheme: "Primary sampling",
    lat: -33,
    lon: 52,
    juld: 23000,
    time_qc: 1,
    position_qc: 1,
    slots: 3,
    status: "no_eligible_data",
    levels: [],
    rejected: [
      { index: 0, reason: "missing", },
      { index: 1, reason: "qc", },
      { index: 2, reason: "qc", },
    ],
  }
  let row = summary(p, None)
  assert_true(row is { "mld_m": Null, "heat_j_m2": Null, .. })
  assert_true(
    row
    is {
      "qc": Number(2, ..),
      "missing": Number(1, ..),
      "accepted": Number(0, ..),
      ..
    },
  )
}

///|
test "optional measurements are scalar numbers or null" {
  assert_eq(number(Some(0)), Json(0.0))
  assert_eq(number(None), Json::null())
  assert_eq(number(Some(-3.25)), Json(-3.25))
}

///|
test "invalid input or missing comparison atlas emits no partial records" {
  for (size, compare) in [(0, false), (33, false), (1, true), (1, false)] {
    let records = []
    let rejected = try {
      run(size, _ => b"invalid", None, levels=true, compare~, emit=line => {
        records.push(line)
      })
      false
    } catch {
      Invalid(_) => true
      _ => false
    }
    assert_true(rejected)
    assert_true(records.is_empty())
  }
}
