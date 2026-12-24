///|
/// Read the fixed, unquoted numeric schema of the two bundled Argo tables.
fn read_profile(csv : String, wmo : String) -> Array[@acoustics.Sample] raise {
  let rows = csv.trim_end().split("\n").to_array()
  let header = "wmo,cycle,profile_index,level_index,lat,lon,p_dbar,t90_C,SP,SA_g_kg,CT_C,rho_kg_m3,sound_m_s,depth_m"
  guard rows.length() > 1 && rows[0].trim_end() == header[:] else {
    fail("unexpected table header")
  }
  let samples : Array[@acoustics.Sample] = []
  for i in 1..<rows.length() {
    let cells = rows[i].trim_end().split(",").to_array()
    guard cells.length() == 14 &&
      cells[0] == wmo[:] &&
      cells[1] == "1" &&
      cells[2] == "0" else {
      fail("unexpected profile or column count")
    }
    samples.push({
      level: @string.parse_int(cells[3]),
      depth_m: @string.parse_double(cells[13]),
      speed_m_s: @string.parse_double(cells[12]),
    })
  }
  samples
}

///|
fn report(csv : String, wmo : String) -> Unit raise {
  let samples = read_profile(csv, wmo)
  guard @acoustics.minimum(samples) is Some(low) else {
    fail("invalid sequence")
  }
  println("Argo \{wmo} (\{samples.length()} levels)")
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
fn main {
  try! report(pacific, "5900400")
  try! report(atlantic, "6902746")
}
