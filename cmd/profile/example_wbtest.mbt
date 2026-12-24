///|
test "South Pacific 5900400, first ascent" {
  let ps = read_profile(pacific, "5900400").sound
  assert_eq(ps.length(), 55)
  guard @acoustics.minimum(ps) is Some(p) else { fail("no minimum") }
  assert_eq(p.level, 45)
  assert_true((p.depth_m - 1194.091442).abs() < 1.0e-6)
  guard @acoustics.vertical(ps, 10, 1000) is Some(t) else { fail("no transit") }
  assert_true((t.two_way_s - 1.3259839937599305).abs() < 1.0e-12)
  assert_true((t.bias_at_1500_m - 4.48799532).abs() < 1.0e-8)
  assert_true(@acoustics.vertical(ps, 10, 1800) is None)
}

///|
test "North Atlantic 6902746, first ascent" {
  let ps = read_profile(atlantic, "6902746").sound
  assert_eq(ps.length(), 109)
  guard @acoustics.minimum(ps) is Some(p) else { fail("no minimum") }
  assert_eq(p.level, 66)
  guard @acoustics.vertical(ps, 10, 1000) is Some(t) else { fail("no transit") }
  assert_true((t.two_way_s - 1.3100716470039542).abs() < 1.0e-12)
  assert_true((t.bias_at_1500_m + 7.44626475).abs() < 1.0e-8)
  assert_true(@acoustics.vertical(ps, 10, 1800) is Some(_))
}

///|
test "recompute CT, depth, density and sound speed for every reference level" {
  for (csv, id) in [(pacific, "5900400"), (atlantic, "6902746")] {
    let rows = csv.trim_end().split("\n").to_array()
    let cast = read_profile(csv, id)
    assert_eq(rows.length(), cast.sound.length() + 1)
    for i, sample in cast.sound {
      let c = rows[i + 1].trim_end().split(",").to_array()
      assert_true(
        (cast.temperature[i].value - @string.parse_double(c[10])).abs() <
        1.0e-10,
      )
      let water = @seawater.state(
        cast.salinity[i].value,
        cast.temperature[i].value,
        @string.parse_double(c[6]),
      ).unwrap()
      assert_true(
        (water.rho_kg_m3 - @string.parse_double(c[11])).abs() < 1.0e-9,
      )
      assert_true(
        (sample.speed_m_s - @string.parse_double(c[12])).abs() < 1.0e-8,
      )
      assert_true((sample.depth_m - @string.parse_double(c[13])).abs() < 1.0e-8)
    }
  }
}

///|
test "mixed layer and heat content from the two recomputed casts" {
  for
    (csv, id, depth, heat) in [
      (pacific, "5900400", 124.85563752, 29.90822310),
      (atlantic, "6902746", 24.75158883, 48.79703086),
    ] {
    let samples = read_profile(csv, id).water_column
    assert_true(
      (@column.mixed_layer_depth(samples, 10, 0.03).unwrap() - depth).abs() <
      1.0e-6,
    )
    assert_true(
      (@column.heat_content(samples, 10, 700).unwrap() / 1.0e9 - heat).abs() <
      1.0e-7,
    )
  }
}

///|
test "largest positive buoyancy frequency squared below the mixed layer" {
  let cast = read_profile(pacific, "5900400")
  let depth = @column.mixed_layer_depth(cast.water_column, 10, 0.03).unwrap()
  let x = @seawater.strongest(cast.parcels, cast.lat, depth).unwrap()
  assert_true((x.n2 - 4.91304040257e-5).abs() < 1.0e-14)
  assert_true((x.top_m - 139.964852).abs() < 1.0e-6)
  assert_true((x.bottom_m - 169.732277).abs() < 1.0e-6)
}

///|
test "a complete ray cycle and an incomplete downward branch on the same cast" {
  let ps = read_profile(pacific, "5900400").sound
  let ray = @acoustics.rays(ps, 3).unwrap()
  let cycle = ray.cycle.unwrap()
  assert_true((cycle.range_m - 46785.504148).abs() < 1.0e-4)
  assert_true((cycle.time_s - 31.529928747).abs() < 1.0e-7)
  let steep = @acoustics.rays(ps, 5).unwrap()
  assert_true(steep.upper.stop is Turn && steep.lower.stop is Edge)
  assert_true(steep.cycle is None)
}

///|
test "the two casts differ in coverage at 1800 metres" {
  let a = read_profile(pacific, "5900400").section
  let b = read_profile(atlantic, "6902746").section
  assert_true(a.at_depth(1800) is Some(Outside))
  assert_true(b.at_depth(1800) is Some(Linear(_, _, _)))
  guard a.at_depth(1000) is Some(Linear(41, 42, v)) else { fail("1000 m") }
  assert_true((v.speed_m_s - 1484.51598447).abs() < 1.0e-7)
  assert_true((v.ct_c - 4.50597622).abs() < 1.0e-7)
}

///|
test "a custom cast keeps original levels and does not fill missing samples" {
  let c = parse_cast("-150,45|0,0,35,14|1,20,35,13|3,40,35,10")
  assert_eq(c.sound.length(), 3)
  assert_true(c.section.at_depth(10) is Some(Linear(0, 1, _)))
  assert_true(c.section.at_depth(30) is Some(Gap))
  assert_true(@acoustics.vertical(c.sound, 0, 30) is None)
  assert_true(@column.heat_content(c.water_column, 0, 30) is None)
}

///|
test "reject malformed custom profiles before starting a report" {
  for
    raw in [
      "", "0,0", "1|0,0,35,12", "181,0|0,0,35,12", "0,-91|0,0,35,12", "0,0|0,1,35",
      "1,1|0,0,35,10|1,0,35,9", "0,0|0,1,35,10|0,2,35,9", "0,0|0,1,35,NaN", "0,0|0,1,999,10",
    ] {
    let rejected = try {
      ignore(parse_cast(raw))
      false
    } catch {
      _ => true
    }
    assert_true(rejected)
  }
}

///|
test "do not mix float identities" {
  let rejected = try {
    ignore(read_profile(atlantic, "5900400"))
    false
  } catch {
    _ => true
  }
  assert_true(rejected)
}

///|
test "filter the two casts and locate the largest absolute gradients" {
  let area = @profiles.box("-135,-34,-132,-31")
  let a = read_profile(pacific, "5900400")
  let b = read_profile(atlantic, "6902746")
  assert_true(area.contains(a.lon, a.lat))
  assert_false(area.contains(b.lon, b.lat))
  guard @profiles.steepest(a.temperature) is Some(t) else { fail("CT") }
  guard @profiles.steepest(b.salinity) is Some(s) else { fail("SA") }
  assert_true((t.per_m + 0.03844947413331).abs() < 1.0e-12)
  assert_true((s.per_m - 0.05425870048045).abs() < 1.0e-12)
}
