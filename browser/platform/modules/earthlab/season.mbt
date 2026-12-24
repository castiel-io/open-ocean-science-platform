///|
/// Parse CRW once. The study sample is contiguous and complete by construction.
/// Each offset reuses the same 30-year climatology and the native event finder.
pub fn lab_cycle(
  base : String,
  study : String,
  ready : (String, (Double) -> String) -> Unit,
) -> Unit raise {
  let history = daily_sst(base, true)
  let rows = daily_sst(study, false)
  let high = seasonal_cycle(history)
  let low = seasonal_cycle(history, cold=true)
  let first = digits(rows[0].stamp[:4])
  let last = digits(rows[rows.length()-1].stamp[:4])
  let valid = Array::make(last-first+1, 0)
  let years = rows.map(r => {
    let y = digits(r.stamp[:4])-first
    valid[y] += 1
    y
  })
  let cycle = Array::makei(365, fn(i) {
    let r : Json = [Json(high[i].normal), Json(high[i].limit), Json(low[i].limit)]
    r
  })
  fn evaluate(offset : Double) -> String {
    let shifted = rows.map(r => {
      SeaDay::{stamp:r.stamp, day:r.day, slot:r.slot, temp:r.temp.map(t=>t+offset)}
    })
    let heat = Array::makei(valid.length(), fn(_) { TailCount::new() })
    let cold = Array::makei(valid.length(), fn(_) { TailCount::new() })
    ignore(tail_events(shifted, high, false, years, heat, false, []))
    ignore(tail_events(shifted, low, true, years, cold, false, []))
    let annual = Array::makei(valid.length(), fn(i) {
      let record : Json = {
        "year":Json(first+i),
        "valid_days":Json(valid[i]),
        "heat":heat[i].report(),
        "cold":cold[i].report(),
      }
      record
    })
    Json::array(annual).stringify()
  }
  ready(Json::array(cycle).stringify(),evaluate)
}

///|
pub fn lab_heat(upper : String, full : String) -> Array[Json] raise {
  heat_records(upper,full,true)
}
