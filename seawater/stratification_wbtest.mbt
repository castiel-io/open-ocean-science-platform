///|
fn parcel(i : Int32, p : Double, s : Double, t : Double) -> Parcel {
  { level: i, p_dbar: p, sa_g_kg: s, ct_c: t, }
}

///|
test "negative or neutral buoyancy is retained but is not a positive peak" {
  let a = parcel(0, 0, 35, 10)
  let b = parcel(1, 10, 35, 11)
  let c = parcel(2, 20, 35, 11)
  let warm = buoyancy(a, b, 0).unwrap()
  assert_true(warm.n2 < 0 && warm.haline == 0 && warm.thermal == warm.n2)
  assert_true(buoyancy(b, c, 0).unwrap().n2 == 0)
  assert_true(strongest([a, b, c], 0, 0) is None)
}

///|
test "opposing temperature and salinity gradients are signed" {
  let a = parcel(7, 30, 35, 14)
  let b = parcel(8, 50, 34.95, 13)
  let x = buoyancy(a, b, 40).unwrap()
  assert_true(x.mid_dbar == 40 && x.thermal > 0 && x.haline < 0)
  assert_true(x.thermal + x.haline == x.n2 && x.n2 > 0)
  assert_true(buoyancy(a, b, -40).unwrap().n2 == x.n2)
}

///|
test "exclude a straddling interval, missing levels and a wide gap" {
  let a = parcel(0, 0, 35, 15)
  let b = parcel(1, 10, 35, 10)
  let c = parcel(2, 30, 35, 9)
  let d = parcel(5, 31, 35, 5)
  let e = parcel(6, 200, 35, 1)
  let ps = [a, b, c, d, e]
  assert_true(strongest(ps, 20, 0).unwrap().mid_dbar == 5)
  assert_true(strongest(ps, 20, 1).unwrap().mid_dbar == 20)
  assert_true(strongest(ps, 20, 10) is None)
  assert_true(buoyancy(c, d, 20) is None)
}

///|
test "invalid endpoints cannot be hidden by a valid midpoint" {
  let a = parcel(0, 20, 30, 10)
  let b = parcel(1, 30, 31, 9)
  assert_true(buoyancy(a, parcel(1, 30, 43, 5), 0) is None)
  assert_true(buoyancy(a, parcel(1, 20, 31, 9), 0) is None)
  assert_true(strongest([a, b, a], 0, 0) is None)
  assert_true(buoyancy(a, b, 91) is None)
  assert_true(strongest([a, b], 0, 0.0 / 0.0) is None)
}
