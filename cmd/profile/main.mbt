///|
priv struct Cast {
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
  let sound : Array[@acoustics.Sample] = []
  let water_column : Array[@column.Sample] = []
  let parcels : Array[@seawater.Parcel] = []
  let temperature : Array[@profiles.Level] = []
  let salinity : Array[@profiles.Level] = []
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
    guard @seawater.depth_m(pressure, lat) is Some(depth_m) else {
      fail("invalid pressure")
    }
    let sa = @string.parse_double(cells[9])
    let ct = @string.parse_double(cells[10])
    guard @seawater.state(sa, ct, pressure) is Some(water) else {
      fail("invalid seawater state")
    }
    parcels.push({ level: index, p_dbar: pressure, sa_g_kg: sa, ct_c: ct, })
    water_column.push({
      level: index,
      depth_m,
      ct_c: ct,
      rho_kg_m3: water.rho_kg_m3,
      sigma0_kg_m3: water.sigma0_kg_m3,
    })
    sound.push({ level: index, depth_m, speed_m_s: water.speed_m_s, })
    temperature.push({ index, depth_m, value: ct, })
    salinity.push({ index, depth_m, value: sa, })
  }
  { lon, lat, sound, water_column, temperature, salinity, parcels, }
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
fn report(cast : Cast, wmo : String) -> Unit raise {
  let samples = cast.sound
  guard @acoustics.minimum(samples) is Some(low) else {
    fail("invalid sequence")
  }
  println("Argo \{wmo} (\{samples.length()} levels)")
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
    @argparse.OptionArg("near", long="near", allow_hyphen_values=true),
    @argparse.OptionArg("box", long="box", allow_hyphen_values=true, default_values=[
      "-180,-90,180,90",
    ]),
  ]).parse()
  let bounds = @profiles.box(args.values["box"][0])
  let casts : Array[(String, Cast)] = []
  let points : Array[@profiles.Position] = []
  for (csv, wmo) in [(pacific, "5900400"), (atlantic, "6902746")] {
    let cast = read_profile(csv, wmo)
    if bounds.contains(cast.lon, cast.lat) {
      casts.push((wmo, cast))
      points.push({ lon: cast.lon, lat: cast.lat, position_qc: 1, })
    }
  }
  match args.values.get("near") {
    Some([text]) => {
      let hits = @profiles.near(text).search(points)
      for hit in hits {
        let (wmo, cast) = casts[hit.index]
        println("Distance to centre: \{hit.distance_km} km")
        report(cast, wmo)
      }
      if !hits.is_empty() {
        return
      }
    }
    None | Some([]) => {
      for (wmo, cast) in casts {
        report(cast, wmo)
      }
      if !casts.is_empty() {
        return
      }
    }
    _ => fail("expected a single radius search")
  }
  println("No sample profiles match the geographic filters.")
}

///|
fn main {
  run() catch {
    e => println("Cannot analyze profiles: \{e}")
  }
}
