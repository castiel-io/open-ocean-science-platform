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
