///|
/// Flat, parallel boundaries. Assume a point source, specular reflections
/// and a constant speed. Angles are measured from horizontal, positive down.
/// All losses are nonnegative and supplied at the frequency of interest.
pub(all) struct FlatChannel {
  water_m : Double
  source_m : Double
  range_m : Double
  speed_m_s : Double
  min_deg : Double
  max_deg : Double
  reflections : Int32
  absorption_db_km : Double
  surface_db : Double
  bottom_db : Double
}

///|
/// Signed image index. Its magnitude counts reflections; negative starts
/// toward the surface, positive toward the bottom. Image zero is direct.
/// The loss is for this path alone, relative to a distance of one metre.
pub(all) struct Arrival {
  image : Int32
  launch_deg : Double
  arrival_deg : Double
  length_m : Double
  time_s : Double
  surface_hits : Int32
  bottom_hits : Int32
  spreading_db : Double
  absorption_db : Double
  reflection_db : Double
  loss_db : Double
  contacts : Array[RayVertex]
}

///|
/// OutsideFan rules out geometric rays for the supplied launch angles.
/// OrderLimit is inconclusive. AboveLimit refers to individual path loss,
/// without any assumption about the phases of the arriving waves.
pub(all) enum Coverage {
  InFan
  OutsideFan
  AboveLimit
  OrderLimit
}

///|
pub(all) struct Receiver {
  depth_m : Double
  arrivals : Array[Arrival]
  best_loss_db : Double?
  spread_s : Double?
  higher_orders_possible : Bool
  coverage : Coverage
}

///|
fn interior(depth : Double, water : Double) -> Bool {
  // Allow for rounding in the subtraction at exactly 1 mm clearance.
  depth >= 0.001 && depth <= water - 0.001 + water * 4.5e-16
}

///|
fn FlatChannel::valid(self : FlatChannel) -> Bool {
  self.water_m >= 1 &&
  self.water_m <= 12000 &&
  interior(self.source_m, self.water_m) &&
  self.range_m >= 1 &&
  self.range_m <= 100000 &&
  self.speed_m_s >= 1200 &&
  self.speed_m_s <= 1900 &&
  self.min_deg >= -90 &&
  self.min_deg <= self.max_deg &&
  self.max_deg <= 90 &&
  self.reflections >= 0 &&
  self.reflections <= 16 &&
  self.absorption_db_km >= 0 &&
  self.absorption_db_km <= 1000 &&
  self.surface_db >= 0 &&
  self.surface_db <= 120 &&
  self.bottom_db >= 0 &&
  self.bottom_db <= 120
}

///|
/// Unfold the receiver into strip k. For a reflected path add the initial
/// and final distances to the boundaries plus one full depth between hits.
/// This avoids subtracting two nearly equal coordinates near a boundary.
fn FlatChannel::vertical(self : FlatChannel, z : Double, k : Int32) -> Double {
  if k == 0 {
    return z - self.source_m
  }
  let down = k > 0
  let h = self.water_m
  let first = if down { h - self.source_m } else { self.source_m }
  let last_bottom = down == (k % 2 != 0)
  let last = if last_bottom { h - z } else { z }
  let distance = first + (k.abs() - 1).to_double() * h + last
  if down {
    distance
  } else {
    -distance
  }
}

///|
fn FlatChannel::angle(self : FlatChannel, dz : Double) -> Double {
  @math.atan2(dz, self.range_m) * (180 / @math.PI)
}

///|
fn FlatChannel::arrival(
  self : FlatChannel,
  k : Int32,
  dz : Double,
  angle : Double,
) -> Arrival {
  let length = @math.hypot(self.range_m, dz)
  let time = length / self.speed_m_s
  let hits = k.abs()
  let bottom = if k > 0 { (hits + 1) / 2 } else { hits / 2 }
  let surface = hits - bottom
  let reflection = self.bottom_db * bottom.to_double() +
    self.surface_db * surface.to_double()
  let spreading = 20.0 * @math.log10(length)
  let absorption = self.absorption_db_km * (length / 1000)
  let contacts : Array[RayVertex] = []
  let first = if k > 0 { self.water_m - self.source_m } else { self.source_m }
  for i in 0..<hits {
    let fraction = (first + i.to_double() * self.water_m) / dz.abs()
    let bed = (i % 2 == 0) == (k > 0)
    contacts.push({
      range_m: self.range_m * fraction,
      depth_m: if bed {
        self.water_m
      } else {
        0.0
      },
      time_s: time * fraction,
    })
  }
  {
    image: k,
    launch_deg: angle,
    arrival_deg: if hits % 2 == 0 {
      angle
    } else {
      -angle
    },
    length_m: length,
    time_s: time,
    surface_hits: surface,
    bottom_hits: bottom,
    spreading_db: spreading,
    absorption_db: absorption,
    reflection_db: reflection,
    loss_db: spreading + absorption + reflection,
    contacts,
  }
}

///|
const ANGLE_MARGIN : Double = 1.0e-12

///|
fn FlatChannel::receive(
  self : FlatChannel,
  z : Double,
  limit : Double?,
) -> Receiver {
  let paths : Array[Arrival] = []
  let mut best = None
  let low = self.min_deg - ANGLE_MARGIN
  let high = self.max_deg + ANGLE_MARGIN
  for k in -self.reflections..<=self.reflections {
    let dz = self.vertical(z, k)
    let angle = self.angle(dz)
    if angle >= low && angle <= high {
      let a = self.arrival(k, dz, angle)
      paths.push(a)
      if best is None || a.loss_db < best.unwrap() {
        best = Some(a.loss_db)
      }
    }
  }
  paths.sort_by((a, b) => {
    if a.length_m == b.length_m {
      a.image.compare(b.image)
    } else {
      a.length_m.compare(b.length_m)
    }
  })
  // Each side's launch angle moves monotonically away from horizontal.
  // If both next images lie beyond the outer limits, no later image
  // can enter the fan. Otherwise conservatively flag a possible omission.
  let next = self.reflections + 1
  let more = self.angle(self.vertical(z, -next)) >= low ||
    self.angle(self.vertical(z, next)) <= high
  let coverage = match best {
    Some(loss) if limit is None || loss <= limit.unwrap() + 1.0e-10 => InFan
    _ if more => OrderLimit
    Some(_) => AboveLimit
    None => OutsideFan
  }
  {
    depth_m: z,
    arrivals: paths,
    best_loss_db: best,
    spread_s: if paths.is_empty() {
      None
    } else {
      Some(paths[paths.length() - 1].time_s - paths[0].time_s)
    },
    higher_orders_possible: more,
    coverage,
  }
}

///|
/// Evaluate a vertical line of 1..64 strictly increasing receiver depths.
/// A loss limit only affects the screening label. All in-fan arrivals up
/// to the reflection cap are retained, ordered by path length then image.
/// This geometric screen cannot establish an oceanic acoustic shadow.
pub fn multipath(
  channel : FlatChannel,
  depths : Array[Double],
  limit_db~ : Double? = None,
) -> Array[Receiver]? {
  guard channel.valid() && depths.length() >= 1 && depths.length() <= 64 else {
    return None
  }
  if limit_db is Some(v) && !(v >= 0 && v <= 1000000) {
    return None
  }
  for i, z in depths {
    guard interior(z, channel.water_m) && (i == 0 || depths[i - 1] < z) else {
      return None
    }
  }
  Some(depths.map(z => channel.receive(z, limit_db)))
}
