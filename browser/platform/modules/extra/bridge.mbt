#export_name("variable")
pub fn inspect(data : Bytes, key : String, units : String) -> String {
  variable(data,key,units) catch { _ => "null" }
}

///|
#export_name("currents")
pub fn integrate(text : String, lon : Double, lat : Double, time : Double, dt : Double, steps : Int, diff : Double, seed : Int, n : Int) -> String {
  particles(text,lon,lat,time,dt,steps,diff,seed,n) catch { _ => "null" }
}

///|
#export_name("optics")
pub fn satellite(chl : String, kd : String, start : Int, baseline : Int, factor : Double, bottom : Double, depth : Double) -> String {
  months(chl,kd,start,baseline,factor,bottom,depth) catch { _ => "null" }
}

///|
#export_name("ice")
pub fn polar(text : FixedArray[String], first : Int, last : Int) -> String {
  let tables = Array::from_fixed_array(text).map(s => @seaice.parse(s)) catch { _ => return "null" }
  let out = @seaice.analyze(tables,first~,last~,detail=true) catch { _ => return "null" }
  Json::array(out).stringify()
}

///|
#export_name("levels")
pub fn levels(text : String, first : Int, last : Int) -> String {
  let epochs = @sealevel.parse(text) catch { _ => return "null" }
  let out = @sealevel.estimate(epochs,first~,last~,detail=true) catch { _ => return "null" }
  Json::array(out).stringify()
}

///|
#export_name("bottom")
pub fn bottom(samples : FixedArray[Double], degrees : Double, bed : FixedArray[Double]) -> String {
  let cast : Array[@acoustics.Sample] = []
  for i in 0..<(samples.length()/3) {
    cast.push({level:samples[3*i].to_int(),depth_m:samples[3*i+1],speed_m_s:samples[3*i+2],})
  }
  let floor : Array[@acoustics.BottomPoint] = []
  for i in 0..<(bed.length()/2) {
    let d = bed[2*i+1]
    floor.push({range_m:bed[2*i],depth_m:if d.is_nan() { None } else { Some(d) },})
  }
  guard @acoustics.trace_bottom(cast,degrees,floor) is Some(pair) else {return "null"}
  let r : Json = {"source_m":Json(pair.source.depth_m),"source_level":Json(pair.source.level),"upper":report(pair.upper),"lower":report(pair.lower)}
  r.stringify()
}

///|
#export_name("channel")
pub fn channel(samples : FixedArray[Double], level : Int, angle : Double, water : Double, range : Double, limit : Int) -> String {
  let cast : Array[@acoustics.Sample] = []
  for i in 0..<(samples.length()/3) {
    cast.push({level:samples[3*i].to_int(),depth_m:samples[3*i+1],speed_m_s:samples[3*i+2],})
  }
  guard @acoustics.trace_channel(cast,level,angle,water,range,limit) is Some(p) else { return "null" }
  channel_report(p,angle,water).stringify()
}

///|
#export_name("coverage")
pub fn coverage(p : FixedArray[Double], depths : FixedArray[Double]) -> String {
  let flat : @acoustics.FlatChannel = {
    water_m:p[0], source_m:p[1], range_m:p[2], speed_m_s:p[3],
    min_deg:p[4], max_deg:p[5], reflections:p[6].to_int(), absorption_db_km:p[7],
    surface_db:p[8], bottom_db:p[9],
  }
  let limit_db = if p[10]<0 { None } else { Some(p[10]) }
  guard @acoustics.multipath(flat,Array::from_fixed_array(depths),limit_db~) is Some(rows) else {return "null"}
  Json::array(rows.map(receiver)).stringify()
}
