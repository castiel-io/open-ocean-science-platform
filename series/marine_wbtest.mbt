///|
test "temperatures and calendars must use a complete historical baseline" {
  let r = daily_sst(
    "date,sst_c\r\n2000-02-28,0\r\n2000-02-29,\r\n2000-03-01,-1.5", false,
  )
  assert_eq(r.map(x => x.slot), [58, -1, 59])
  assert_true(r[1].temp is None)
  for
    bad in [
      "1900-02-29,10", "2024-01-01,10\n2024-01-01,11", "2024-13-30,1", "2024-02-28,99",
      "2024-01-01,NaN", "2024-01-01,2,0",
    ] {
    rejects(() => ignore(daily_sst("date,sst_c\n" + bad, false)))
  }
  for bad in ["1990-01-01,10", "1990-01-01,1\n1990-01-03,1", "1990-01-01,"] {
    rejects(() => ignore(daily_sst("date,sst_c\n" + bad, true)))
  }
  let cycle = Array::makei(365, i => Season::{
    normal: i.to_double(),
    limit: i.to_double() + 1.0,
  })
  let leap = at_day(cycle, -1)
  assert_true(leap.normal == 58.5 && leap.limit == 59.5)
}

///|
test "qualify before joining and never bridge unknown temperatures or dates" {
  fn events(mask : String) -> Array[(Int32, Int32)] {
    let days : Array[SeaDay] = []
    let hot = []
    for i in 0..<mask.length() {
      if mask[i] == '-' {
        continue
      }
      days.push({
        day: i,
        stamp: "",
        slot: i,
        temp: if mask[i] == '?' {
          None
        } else {
          Some(10.0)
        },
      })
      hot.push(mask[i] == '1')
    }
    episodes(days, hot)
  }
  assert_eq(events("111101111"), [])
  assert_eq(events("111110011111011111"), [(0, 18)])
  assert_eq(events("1111100011111"), [(0, 5), (8, 13)])
  assert_eq(events("11111?11111"), [(0, 5), (6, 11)])
  assert_eq(events("11111-11111"), [(0, 5), (5, 10)])
  assert_eq(events("111-111"), [])
}

///|
test "seasonal percentiles include adjacent years cyclically and omit leap days" {
  let rows : Array[SeaDay] = []
  for i in 0..<365 {
    for j in 0..<30 {
      rows.push({
        stamp: "",
        slot: i,
        day: 0,
        temp: Some(if i == 364 { 20.0 } else { j.to_double() }),
      })
    }
  }
  rows.push({ stamp: "", slot: -1, day: 0, temp: Some(-2.0), })
  let cycle = seasonal_cycle(rows)
  assert_true((cycle[180].normal - 14.5).abs() < 1.0e-10)
  assert_true((cycle[180].limit - 26.1).abs() < 1.0e-10)
  assert_true(cycle[0].normal > cycle[180].normal)
}
