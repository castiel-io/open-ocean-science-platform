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
  let row = summary(p)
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
