///|
#export_name("wave")
pub fn wave(period : Double, height : Double, depth : Double) -> String {
  guard @waves.shoal(period, height, 200.0, depth) is Some(h) &&
    @waves.solve(period, depth, h) is Some(w) else { return "null" }
  let r : Json = {"height": Json(h), "wavelength": Json(w.wavelength_m), "group": Json(w.group_m_s), "phase": Json(w.phase_m_s), "flux": Json(w.flux_w_m)}
  r.stringify()
}

///|
#export_name("tide")
pub fn tide(observations : FixedArray[Double], days : Int, terms : Int) -> String {
  let train : Array[@tides.Sample] = []
  let holdout : Array[@tides.Sample] = []
  let origin = (60 - days) * 24
  for i, z in observations {
    if i >= origin && z.abs() < 100 {
      let sample : @tides.Sample = {hours: (i - origin).to_double(),level_m:z}
      if i < 1440 {train.push(sample)} else {holdout.push(sample)}
    }
  }
  let model = if terms==12 { @tides.fit_extended(train) } else { @tides.fit(train) }
  guard model is Some(m) && @tides.evaluate(m,holdout) is Some(e) else { return "null" }
  let prediction = Array::makei(168, fn(h) { @tides.predict(m,(days * 24 + h).to_double()).unwrap() })
  let r : Json = {"n":Json(e.count), "bias":Json(e.bias_m), "mae":Json(e.mae_m), "rmse":Json(e.rmse_m), "peak":Json(e.max_abs_m), "predicted":Json(prediction)}
  r.stringify()
}

///|
#export_name("phase")
pub fn phase(text : String) -> String {
  let values = @climate.parse_seasons(text) catch { _ => return "null" }
  Json(@climate.classify(values).map(fn(p){
    match p {
      Warm => 1
      Cold => -1
      _ => 0
    }
  })).stringify()
}

///|
#export_name("power")
pub fn power(wind : Double, depth : Double, share : Double) -> String {
  let spectrum : Array[Double?] = Array::make(47, Some(0))
  spectrum[14] = Some(25 * share)
  spectrum[24] = Some(25 * (1 - share))
  guard @series.wind_density(wind) is Some(w) &&
    @series.wave_power(spectrum) is Some(deep) &&
    @series.wave_power(spectrum,depth_m=depth) is Some(finite) else { return "null" }
  let r : Json = {"wind":Json(w), "deep":Json(deep/1000), "finite":Json(finite/1000)}
  r.stringify()
}

///|
#export_name("cycle")
pub fn cycle(
  base : String,
  study : String,
  ready : (String, (Double) -> String) -> Unit,
) -> Bool {
  @series.lab_cycle(base,study,ready) catch { _ => return false }
  true
}

///|
#export_name("series")
pub fn series(a : String, b : String) -> String {
  let rows = @series.lab_heat(a,b) catch { _ => return "null" }
  Json::array(rows).stringify()
}

///|
#export_name("ice")
pub fn ice(text : String) -> String {
  let values = @seaice.parse(text) catch { _ => return "null" }
  let rows = @seaice.analyze([values],detail=true) catch { _ => return "null" }
  Json::array(rows).stringify()
}

///|
#export_name("levels")
pub fn levels(text : String,start : Int,first : Int, last : Int) -> String {
  let all = @sealevel.parse(text) catch { _ => return "null" }
  let period = all.filter(fn(x) {x.decimal_year >= start.to_double() && x.decimal_year < 2025.0})
  let rows = @sealevel.estimate(period,first~,last~,detail=true) catch { _ => return "null" }
  Json::array(rows).stringify()
}
