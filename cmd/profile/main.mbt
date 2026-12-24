///|
priv struct Cast {
  section : @seawater.Section
  lat : Double
  lon : Double
  sound : Array[@acoustics.Sample]
  water_column : Array[@column.Sample]
  parcels : Array[@seawater.Parcel]
  temperature : Array[@profiles.Level]
  salinity : Array[@profiles.Level]
}

///|
/// Read the fixed, unquoted numeric schema of the two bundled Argo tables.
fn read_profile(csv : String, wmo : String) -> Cast raise {
  let rows = csv.trim_end().split("\n").to_array()
  let header = "wmo,cycle,profile_index,level_index,lat,lon,p_dbar,t90_C,SP,SA_g_kg,CT_C,rho_kg_m3,sound_m_s,depth_m"
  guard rows.length() > 1 && rows[0].trim_end() == header[:] else {
    fail("unexpected table header")
  }
  let parcels : Array[@seawater.Parcel] = []
  let mut lon = 0.0
  let mut lat = 0.0
  for i in 1..<rows.length() {
    let cells = rows[i].trim_end().split(",").to_array()
    guard cells.length() == 14 &&
      cells[0] == wmo[:] &&
      cells[1] == "1" &&
      cells[2] == "0" else {
      fail("unexpected profile or column count")
    }
    let y = @string.parse_double(cells[4])
    let x = @string.parse_double(cells[5])
    guard x.abs() <= 180 && y.abs() <= 90 && (i == 1 || (x == lon && y == lat)) else {
      fail("position changed within one cast")
    }
    lon = x
    lat = y
    let index = @string.parse_int(cells[3])
    let pressure = @string.parse_double(cells[6])
    let sa = @string.parse_double(cells[9])
    let t = @string.parse_double(cells[7])
    guard @seawater.conservative_temperature(sa, t, pressure) is Some(ct) else {
      fail("temperature conversion failed")
    }
    parcels.push({ level: index, p_dbar: pressure, sa_g_kg: sa, ct_c: ct, })
  }
  prepare_cast(lon, lat, parcels)
}

///|
/// A single user-supplied cast. Original level numbers preserve sampling gaps.
/// The first pair is longitude and latitude. Each subsequent record supplies
/// index, sea pressure, Absolute Salinity and Conservative Temperature.
fn parse_cast(text : String) -> Cast raise {
  let parts = text.split("|").to_array()
  guard parts.length() >= 2 else {
    fail("expected coordinates and at least one sample")
  }
  let coordinates = parts[0].split(",").to_array()
  guard coordinates.length() == 2 else { fail("expected longitude,latitude") }
  let lon = @string.parse_double(coordinates[0])
  let lat = @string.parse_double(coordinates[1])
  let parcels : Array[@seawater.Parcel] = []
  for i in 1..<parts.length() {
    let fields = parts[i].split(",").to_array()
    guard fields.length() == 4 else {
      fail("expected level,p_dbar,SA_g_kg,CT_C")
    }
    parcels.push({
      level: @string.parse_int(fields[0]),
      p_dbar: @string.parse_double(fields[1]),
      sa_g_kg: @string.parse_double(fields[2]),
      ct_c: @string.parse_double(fields[3]),
    })
  }
  prepare_cast(lon, lat, parcels)
}

///|
fn prepare_cast(
  lon : Double,
  lat : Double,
  parcels : Array[@seawater.Parcel],
) -> Cast raise {
  let sound : Array[@acoustics.Sample] = []
  let water_column : Array[@column.Sample] = []
  let temperature : Array[@profiles.Level] = []
  let salinity : Array[@profiles.Level] = []
  guard lon.abs() <= 180 &&
    @seawater.Section::new(parcels, lat) is Some(section) else {
    fail("invalid cast")
  }
  for row in section.readings() {
    let index = row.level
    let depth_m = row.depth_m
    let v = row.values
    water_column.push({
      level: index,
      depth_m,
      ct_c: v.ct_c,
      rho_kg_m3: v.rho_kg_m3,
      sigma0_kg_m3: v.sigma0_kg_m3,
    })
    sound.push({ level: index, depth_m, speed_m_s: v.speed_m_s, })
    temperature.push({ index, depth_m, value: v.ct_c, })
    salinity.push({ index, depth_m, value: v.sa_g_kg, })
  }
  { section, lon, lat, sound, water_column, temperature, salinity, parcels, }
}

///|
fn gradient(
  name : String,
  unit : String,
  points : Array[@profiles.Level],
) -> Unit {
  match @profiles.steepest(points) {
    None => println("  \{name}: no supported gradient")
    Some(g) =>
      println(
        "  Steepest \{name}: \{g.per_m} \{unit} at \{g.from_m}-\{g.to_m} m",
      )
  }
}

///|
fn ray_end(branch : @acoustics.RayBranch) -> String {
  let label = match branch.stop {
    Turn => "turn"
    Edge => "coverage edge"
    Gap => "gap"
    Contact => "critical sample"
  }
  "\{label} at \{branch.endpoint.depth_m} m"
}

///|
fn describe(v : @seawater.Values) -> String {
  "SA \{v.sa_g_kg} g/kg, CT \{v.ct_c} deg C, density \{v.rho_kg_m3} kg/m^3, sound \{v.speed_m_s} m/s, sigma0 \{v.sigma0_kg_m3} kg/m^3"
}

///|
fn report(
  cast : Cast,
  label : String,
  angle : Double,
  depths : Array[Double],
) -> Unit raise {
  let samples = cast.sound
  guard @acoustics.minimum(samples) is Some(low) else {
    fail("invalid sequence")
  }
  println("\{label} (\{samples.length()} levels)")
  for z in depths {
    let result = match cast.section.at_depth(z) {
      Some(Outside) => "outside coverage"
      Some(Gap) => "gap"
      Some(Sample(i, v)) => "sample \{i}: \{describe(v)}"
      Some(Linear(i, j, v)) => "linear \{i}-\{j}: \{describe(v)}"
      None => fail("invalid depth")
    }
    println("  \{z} m: \{result}")
  }
  match @column.mixed_layer_depth(cast.water_column, 10, 0.03) {
    Some(d) => {
      println("  Mixed layer depth: \{d} m")
      match @seawater.strongest(cast.parcels, cast.lat, d) {
        Some(x) =>
          println(
            "  Peak N^2 below mixed layer: \{x.n2} s^-2 at \{x.top_m}-\{x.bottom_m} m",
          )
        None => println("  No supported positive N^2 below mixed layer")
      }
    }
    None => println("  Mixed layer depth: unavailable")
  }
  match @column.heat_content(cast.water_column, 10, 700) {
    Some(j) => println("  Heat content (10-700 m): \{j/1.0e9} GJ/m^2")
    None => println("  Heat content (10-700 m): incomplete coverage")
  }
  gradient("CT", "deg C/m", cast.temperature)
  gradient("SA", "(g/kg)/m", cast.salinity)
  println("  Sampled minimum: \{low.speed_m_s} m/s at \{low.depth_m} m")
  guard @acoustics.rays(samples, angle) is Some(ray) else {
    fail("invalid ray")
  }
  println(
    "  Ray at \{angle} deg: upper \{ray_end(ray.upper)}, lower \{ray_end(ray.lower)}",
  )
  match ray.cycle {
    Some(c) =>
      println("  Ray cycle: \{c.range_m/1000.0} km horizontal, \{c.time_s} s")
    None => println("  Ray cycle: two interior turns required")
  }
  for bottom in [1000.0, 1800.0] {
    let label = "  10-\{bottom} m"
    match @acoustics.vertical(samples, 10.0, bottom) {
      None => println("\{label}: incomplete coverage")
      Some(t) => {
        println("\{label}: round trip \{t.two_way_s} s")
        println("    Effective speed: \{t.effective_speed_m_s} m/s")
        println("    Distance bias at 1500 m/s: \{t.bias_at_1500_m} m")
      }
    }
  }
}

///|
fn run() -> Unit raise {
  let args = @argparse.Command("profile", options=[
    @argparse.OptionArg(
      "cast",
      long="cast",
      about="One cast: lon,lat|level,p_dbar,SA_g_kg,CT_C|... (quote the argument)",
      allow_hyphen_values=true,
    ),
    @argparse.OptionArg(
      "depths",
      long="depths",
      about="Query depths in metres, for example 10,500,1000",
    ),
    @argparse.OptionArg(
      "angle",
      long="angle",
      about="Ray angle from horizontal in degrees (0.1 to 10)",
      default_values=["3"],
    ),
    @argparse.OptionArg(
      "near",
      long="near",
      about="Centre longitude,latitude and search radius in km",
      allow_hyphen_values=true,
    ),
    @argparse.OptionArg(
      "box",
      long="box",
      about="West,south,east,north in degrees. West > east crosses 180 degrees.",
      allow_hyphen_values=true,
      default_values=["-180,-90,180,90"],
    ),
  ]).parse()
  let bounds = @profiles.box(args.values["box"][0])
  let depths : Array[Double] = []
  match args.values.get("depths") {
    Some([text]) =>
      for item in text.split(",") {
        let z = @string.parse_double(item)
        guard z >= 0 && !z.is_inf() else { fail("expected nonnegative depths") }
        depths.push(z)
      }
    None | Some([]) => ()
    _ => fail("expected --depths=10,500,1000")
  }
  let angle = @string.parse_double(args.values["angle"][0])
  guard angle >= 0.1 && angle <= 10 else {
    fail("expected --angle between 0.1 and 10 degrees")
  }
  let casts : Array[(String, Cast)] = []
  let points : Array[@profiles.Position] = []
  let inputs = match args.values.get("cast") {
    Some([text]) => [("Input profile", parse_cast(text))]
    None | Some([]) =>
      [
        ("Argo 5900400", read_profile(pacific, "5900400")),
        ("Argo 6902746", read_profile(atlantic, "6902746")),
      ]
    _ => fail("expected a single --cast")
  }
  for (label, cast) in inputs {
    if bounds.contains(cast.lon, cast.lat) {
      casts.push((label, cast))
      points.push({ lon: cast.lon, lat: cast.lat, position_qc: 1, })
    }
  }
  match args.values.get("near") {
    Some([text]) => {
      let hits = @profiles.near(text).search(points)
      for hit in hits {
        let (label, cast) = casts[hit.index]
        println("Distance to centre: \{hit.distance_km} km")
        report(cast, label, angle, depths)
      }
      if !hits.is_empty() {
        return
      }
    }
    None | Some([]) => {
      for (label, cast) in casts {
        report(cast, label, angle, depths)
      }
      if !casts.is_empty() {
        return
      }
    }
    _ => fail("expected a single radius search")
  }
  println("No profiles match the geographic filters.")
}

///|
fn main {
  run() catch {
    _ =>
      @cli.invalid(
        "Cannot analyze profile. Check --cast, --depths, --box, --near and --angle (0.1 to 10 degrees).",
      )
  }
}
