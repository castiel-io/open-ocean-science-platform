///|
fn numbers(text : String, limit : Int32) -> Array[Double] raise {
  let xs = []
  for s in text.split(",") {
    guard xs.length() < limit && !s.is_empty() && s.length() <= 48 else {
      fail("bad field")
    }
    xs.push(@string.parse_double(s))
  }
  xs
}

///|
fn arrival(a : @acoustics.Arrival) -> Json {
  let contacts : Array[Json] = []
  for hit in a.contacts {
    contacts.push({
      "range_m": Json(hit.range_m),
      "depth_m": Json(hit.depth_m),
      "time_s": Json(hit.time_s),
    })
  }
  {
    "image": Json(a.image),
    "launch_deg": Json(a.launch_deg),
    "arrival_deg": Json(a.arrival_deg),
    "length_m": Json(a.length_m),
    "time_s": Json(a.time_s),
    "surface_hits": Json(a.surface_hits),
    "bottom_hits": Json(a.bottom_hits),
    "spreading_db": Json(a.spreading_db),
    "absorption_db": Json(a.absorption_db),
    "reflection_db": Json(a.reflection_db),
    "loss_db": Json(a.loss_db),
    "contacts": Json::array(contacts),
  }
}

///|
fn optional(value : Double?) -> Json {
  match value {
    Some(v) => Json(v)
    None => Json::null()
  }
}

///|
fn receiver(r : @acoustics.Receiver) -> Json {
  let label = match r.coverage {
    InFan => "in_fan"
    OutsideFan => "outside_fan"
    AboveLimit => "above_limit"
    OrderLimit => "order_limit"
  }
  {
    "kind": "receiver",
    "depth_m": Json(r.depth_m),
    "coverage": Json(label),
    "higher_orders_possible": Json(r.higher_orders_possible),
    "best_loss_db": optional(r.best_loss_db),
    "spread_s": optional(r.spread_s),
    "arrivals": Json::array(r.arrivals.map(arrival)),
  }
}

///|
fn run() -> Unit raise {
  let args = @argparse.Command(
    "multipath",
    about="Specular image paths in a flat constant-speed channel. Angles are positive down from horizontal.",
    options=[
      @argparse.OptionArg(
        "channel",
        long="channel",
        required=true,
        about="Water depth,source depth,horizontal range (m),speed (m/s)",
      ),
      @argparse.OptionArg(
        "depths",
        long="depths",
        required=true,
        about="1..64 increasing receiver depths in metres, comma-separated",
      ),
      @argparse.OptionArg(
        "fan",
        long="fan",
        required=true,
        allow_hyphen_values=true,
        about="Minimum,maximum launch angles in degrees (-90..90)",
      ),
      @argparse.OptionArg(
        "reflections",
        long="reflections",
        required=true,
        about="Maximum number of reflections, 0..16",
      ),
      @argparse.OptionArg(
        "loss",
        long="loss",
        required=true,
        about="Absorption (dB/km),surface loss (dB/hit),bottom loss (dB/hit)",
      ),
      @argparse.OptionArg(
        "limit-db",
        long="limit-db",
        about="Optional maximum individual path loss in dB relative to 1 m",
      ),
    ],
  ).parse()
  fn one(key : String) -> String raise {
    guard args.values.get(key) is Some([text]) else {
      fail("expected one value")
    }
    text
  }
  guard numbers(one("channel"), 4) is [water_m, source_m, range_m, speed_m_s] &&
    numbers(one("fan"), 2) is [min_deg, max_deg] &&
    numbers(one("loss"), 3) is [absorption_db_km, surface_db, bottom_db] else {
    fail("invalid dimensions")
  }
  let raw = one("reflections")
  guard raw.length() <= 2 else { fail("bad reflection count") }
  let reflections = @string.parse_int(raw)
  let limit_db = match args.values.get("limit-db") {
    None | Some([]) => None
    Some([s]) if s.length() <= 48 => Some(@string.parse_double(s))
    _ => fail("bad loss limit")
  }
  let channel : @acoustics.FlatChannel = {
    water_m,
    source_m,
    range_m,
    speed_m_s,
    min_deg,
    max_deg,
    reflections,
    absorption_db_km,
    surface_db,
    bottom_db,
  }
  let depths = numbers(one("depths"), 64)
  guard @acoustics.multipath(channel, depths, limit_db~) is Some(rows) else {
    fail("invalid channel")
  }
  let settings : Json = {
    "kind": "flat_channel",
    "water_m": Json(water_m),
    "source_m": Json(source_m),
    "range_m": Json(range_m),
    "speed_m_s": Json(speed_m_s),
    "min_deg": Json(min_deg),
    "max_deg": Json(max_deg),
    "reflections": Json(reflections),
    "absorption_db_km": Json(absorption_db_km),
    "surface_db": Json(surface_db),
    "bottom_db": Json(bottom_db),
    "limit_db": optional(limit_db),
  }
  println(settings.stringify())
  for r in rows {
    println(receiver(r).stringify())
  }
}

///|
fn main {
  run() catch {
    _ =>
      @cli.invalid(
        "Invalid flat channel, receiver depths, launch angles or losses. See --help.",
      )
  }
}
