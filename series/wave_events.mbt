///|
priv struct WaveHeight {
  tick : Int32
  utc : String
  metres : Double
}

///|
/// A half-hour maximum separation is for series with half-hourly or more
/// frequent wave reports. Intermediate weather rows with no WVHT are common.
/// A missed half-hourly report leaves a longer gap and splits the event.
const MAX_GAP_MIN : Int32 = 30

///|
/// Exploratory clusters at or above the empirical 95th percentile, using
/// the nearest rank over this input's valid significant wave heights.
/// Neither a warning threshold nor an estimate of storm duration. Span
/// measures only time from first to last qualifying sample. Ties retain
/// the earliest peak and the earliest longest event.
fn wave_events(text : String, detail : Bool) -> Array[Json] raise {
  let valid : Array[WaveHeight] = []
  let mut count = 0
  fn record(tick : Int32, utc : String, height : Double?) -> Unit {
    count += 1
    if height is Some(metres) {
      valid.push({ tick, utc, metres, })
    }
  }
  ignore(ndbc(text.trim(), false, capture=Some(record)))
  let sorted = valid.map(h => h.metres)
  sorted.sort()
  let n = sorted.length()
  let mut threshold : Double? = None
  let mut maximum : Double? = None
  let mut peak_utc = Json::null()
  let mut qualifying = 0
  let mut events = 0
  let mut longest = Json::null()
  let mut longest_span = -1
  let rows = [Json::null()]
  if n > 0 {
    let cutoff = sorted[(95 * n + 99) / 100 - 1]
    threshold = Some(cutoff)
    let mut i = 0
    while i < n {
      let start = valid[i]
      i += 1
      if start.metres < cutoff {
        continue
      }
      let mut peak = start
      let mut last = start
      let mut samples = 1
      while i < n &&
            valid[i].metres >= cutoff &&
            valid[i].tick - last.tick <= MAX_GAP_MIN {
        last = valid[i]
        if last.metres > peak.metres {
          peak = last
        }
        i += 1
        samples += 1
      }
      if maximum is None || peak.metres > maximum.unwrap() {
        maximum = Some(peak.metres)
        peak_utc = Json(peak.utc)
      }
      let span = last.tick - start.tick
      let row : Json = {
        "kind": "wave_event",
        "start_utc": Json(start.utc),
        "end_utc": Json(last.utc),
        "span_min": Json(span),
        "samples": Json(samples),
        "peak_m": Json(peak.metres),
        "peak_utc": Json(peak.utc),
      }
      events += 1
      qualifying += samples
      if span > longest_span {
        longest = row
        longest_span = span
      }
      if detail {
        rows.push(row)
      }
    }
  }
  rows[0] = {
    "kind": "wave_events",
    "count": Json(count),
    "valid_count": Json(n),
    "threshold_m": number(threshold),
    "percentile": 95,
    "max_gap_min": Json(MAX_GAP_MIN),
    "qualifying_count": Json(qualifying),
    "event_count": Json(events),
    "longest": longest,
    "peak_m": number(maximum),
    "peak_utc": peak_utc,
  }
  rows
}
