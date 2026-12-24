///|
/// Input has already passed timestamp validation. Keep seconds as a Double
/// so that dates before 1970 and long gaps do not overflow Int32.
fn instant(text : String) -> Double {
  fn digits(start : Int32, stop : Int32) -> Int32 {
    let mut x = 0
    for i in start..<stop {
      x = 10 * x + text[i].to_int() - 48
    }
    x
  }
  let year = digits(0, 4)
  let prior = year - 1
  let m = digits(4, 6)
  let leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
  let days = prior * 365 +
    prior / 4 -
    prior / 100 +
    prior / 400 +
    [0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334][m - 1] +
    (if leap && m > 2 { 1 } else { 0 }) +
    digits(6, 8) -
    1
  days.to_double() * 86400 +
  (digits(8, 10) * 3600 + digits(10, 12) * 60 + digits(12, 14)).to_double()
}

///|
priv struct Fix {
  row : Entry
  pos : @globe.Point
  time : Double
}

///|
/// Keep a break at a missing observation, a repeated or skipped cycle,
/// or a time tie. A surface displacement does not measure a subsurface path.
fn ResultSet::report_track(self : ResultSet, emit : (String) -> Unit) -> Unit {
  let counts : Map[Int32, Int32] = Map([])
  for row in self.rows {
    counts[row.cycle] = counts.get(row.cycle).unwrap_or(0) + 1
  }
  let mut previous : Fix? = None
  let mut links = 0
  let mut valid = 0
  let mut distance = 0.0
  let mut offset = 0.0
  for row in self.rows {
    let reason = if counts[row.cycle] > 1 {
      "duplicate_cycle"
    } else if row.observed is None {
      "missing_time"
    } else if row.lon is None || row.lat is None {
      "missing_position"
    } else {
      ""
    }
    let mut xyz = Json::null()
    let mut longitude = Json::null()
    let mut leg = Json::null()
    let mut status = reason
    if reason == "" {
      let lon = row.lon.unwrap()
      let lat = row.lat.unwrap()
      let pos = @globe.project(lon, lat, 0).unwrap()
      let time = instant(row.observed.unwrap())
      valid += 1
      xyz = Json([pos.x_m, pos.y_m, pos.z_m])
      status = "start"
      match previous {
        None => offset = 0
        Some(last) => {
          let dt = time - last.time
          if last.row.cycle + 1 != row.cycle || dt <= 0 {
            offset = 0
            status = if dt <= 0 { "time_tie" } else { "cycle_gap" }
          } else {
            let delta = pos.lon - last.pos.lon
            if delta > 180 {
              offset -= 360
            } else if delta < -180 {
              offset += 360
            }
            let start : @profiles.Near = {
              lon: last.pos.lon,
              lat: last.pos.lat,
              radius_km: 0,
            }
            let km = start.distance_km(pos.lon, pos.lat).unwrap()
            links += 1
            distance += km
            status = "linked"
            leg = {
              "elapsed_s": Json(dt),
              "distance_km": Json(km),
              "displacement_m_s": Json(km * 1000 / dt),
            }
          }
        }
      }
      longitude = Json(pos.lon + offset)
      previous = Some({ row, pos, time, })
    } else {
      previous = None
    }
    let record : Json = {
      "kind": "fix",
      "entry": entry(row),
      "status": Json(status),
      "xyz_m": xyz,
      "unwrapped_lon": longitude,
      "leg": leg,
    }
    emit(record.stringify())
  }
  let summary : Json = {
    "kind": "track",
    "scanned": Json(self.scanned),
    "matched": Json(self.matched),
    "usable": Json(valid),
    "links": Json(links),
    "runs": Json(valid - links),
    "distance_km": Json(distance),
  }
  emit(summary.stringify())
}
