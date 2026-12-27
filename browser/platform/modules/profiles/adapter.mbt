///|
#export_name("distance")
pub fn distance(x : Double, y : Double, lon : Double, lat : Double) -> Double {
  let origin : @profiles.Near = { lon: x, lat: y, radius_km: 20016, }
  origin.distance_km(lon, lat).unwrap_or(-1.0)
}

///|
#export_name("sigma")
pub fn sigma(s : Double, t : Double, p : Double) -> Double {
  guard @seawater.state(s, t, p) is Some(state) else { return -1000.0 }
  state.sigma0_kg_m3
}

///|
#export_name("analyze")
pub fn analyze(
  rows : FixedArray[Double],
  lat : Double,
  top : Double,
  bottom : Double,
  source : Int32,
  receiver : Double,
  angles : FixedArray[Double],
  water : Double,
  range : Double,
  absorption : Double,
  aperture : Double,
  result : (String, Double) -> Unit,
  stratification : (Double, Double) -> Unit,
  path : (Double, Double, Double, Double, String) -> Unit,
  arrival : (Int32, Double, Double, Double, Double, Int32, Int32, FixedArray[Double]) -> Unit,
) -> Bool {
  let sounds : Array[@acoustics.Sample] = []
  let cast : Array[@column.Sample] = []
  let parcels : Array[@seawater.Parcel] = []
  let ct : Array[@profiles.Level] = []
  let sa : Array[@profiles.Level] = []
  guard rows.length() % 7 == 0 && rows.length() >= 7 else { return false }
  for j in 0..<(rows.length() / 7) {
    let i = j * 7
    let level = rows[i].to_int()
    let z = rows[i + 1]
    let t = rows[i + 2]
    let s = rows[i + 3]
    let rho = rows[i + 4]
    let c = rows[i + 5]
    let p = rows[i + 6]
    guard @seawater.state(s, t, p) is Some(v) else { return false }
    sounds.push({ level, depth_m: z, speed_m_s: c, })
    cast.push({
      level,
      depth_m: z,
      ct_c: t,
      rho_kg_m3: rho,
      sigma0_kg_m3: v.sigma0_kg_m3,
    })
    parcels.push({ level, p_dbar: p, sa_g_kg: s, ct_c: t, })
    ct.push({ index: level, depth_m: z, value: t, })
    sa.push({ index: level, depth_m: z, value: s, })
  }
  for i in 1..<parcels.length() {
    if @seawater.buoyancy(parcels[i - 1], parcels[i], lat) is Some(pair) &&
      pair.bottom_m - pair.top_m <= 100.0 {
      stratification((pair.top_m + pair.bottom_m) * 0.5, pair.n2)
    }
  }
  guard @acoustics.minimum(sounds) is Some(low) else { return false }
  result("cMin", low.speed_m_s)
  result("zMin", low.depth_m)
  if @column.mixed_layer_depth(cast, 10, 0.03) is Some(h) {
    result("mld", h)
    if @seawater.strongest(parcels, lat, h) is Some(q) {
      result("n2", q.n2)
      result("n2Top", q.top_m)
      result("n2Bottom", q.bottom_m)
    }
  }
  if @column.heat_content(cast, top, bottom) is Some(q) {
    result("heatGJ", q / 1.0e9)
  }
  if @profiles.steepest(ct) is Some(g) {
    result("dT", g.per_m)
    result("dTTop", g.from_m)
    result("dTBottom", g.to_m)
  }
  if @profiles.steepest(sa) is Some(g) {
    result("dS", g.per_m)
    result("dSTop", g.from_m)
    result("dSBottom", g.to_m)
  }
  if @acoustics.vertical(sounds, 10, receiver) is Some(q) {
    result("twoWay", q.two_way_s)
    result("effectiveSpeed", q.effective_speed_m_s)
    result("bias", q.bias_at_1500_m)
  }
  let src = sounds[source]
  if src.level == low.level &&
    @acoustics.rays(sounds, angles[0].abs()) is Some(pair) {
    if pair.upper.stop is Turn {
      result("upper", pair.upper.endpoint.depth_m)
    }
    if pair.lower.stop is Turn {
      result("lower", pair.lower.endpoint.depth_m)
    }
    if pair.cycle is Some(k) {
      result("cycleM", k.range_m)
      result("cycleS", k.time_s)
    }
  }
  let channel : @acoustics.FlatChannel = {
    water_m: water,
    source_m: src.depth_m,
    range_m: range,
    speed_m_s: src.speed_m_s,
    min_deg: -aperture,
    max_deg: aperture,
    reflections: 6,
    absorption_db_km: absorption,
    surface_db: 0,
    bottom_db: 0,
  }
  if @acoustics.multipath(channel, [receiver]) is Some(rs) {
    let rx = rs[0]
    result("arrivalCount", rx.arrivals.length().to_double())
    result(
      "higherOrdersPossible",
      if rx.higher_orders_possible {
        1.0
      } else {
        0.0
      },
    )
    if rx.best_loss_db is Some(loss) {
      result("bestLoss", loss)
    }
    if rx.spread_s is Some(span) {
      result("spread", span)
    }
    for a in rx.arrivals {
      // Keep the model's own coordinates and travel times at each contact.
      let vertices : Array[Double] = [0, src.depth_m, 0]
      for hit in a.contacts {
        vertices.push(hit.range_m)
        vertices.push(hit.depth_m)
        vertices.push(hit.time_s)
      }
      vertices.push(range)
      vertices.push(rx.depth_m)
      vertices.push(a.time_s)
      arrival(
        a.image,
        a.launch_deg,
        a.length_m,
        a.time_s,
        a.loss_db,
        a.surface_hits,
        a.bottom_hits,
        FixedArray::from_array(vertices),
      )
    }
  }
  for angle in angles {
    guard @acoustics.trace_channel(sounds, src.level, angle, water, range, 64)
      is Some(full) else {
      continue
    }
    path(angle, 0, src.depth_m, 0, "start")
    let end = full.endpoint
    let n = if sounds.length() > 4096 { 64 } else { 240 }
    for j in 1..<n {
      let x = end.range_m * j.to_double() / n.to_double()
      if x >= 1 &&
        @acoustics.trace_channel(sounds, src.level, angle, water, x, 64)
        is Some(pt) {
        path(angle, x, pt.endpoint.depth_m, pt.endpoint.time_s, "sample")
      }
    }
    for e in full.events {
      let kind = match e.kind {
        RefractTurn => "turn"
        SurfaceBounce => "surface"
        BottomBounce => "bottom"
      }
      path(angle, e.point.range_m, e.point.depth_m, e.point.time_s, kind)
    }
    let stop = match full.stop {
      RangeReached => "range"
      EventLimit => "limit"
      ProfileEdge => "edge"
      ProfileGap => "gap"
      CriticalContact => "critical"
    }
    path(angle, end.range_m, end.depth_m, end.time_s, stop)
  }
  true
}
