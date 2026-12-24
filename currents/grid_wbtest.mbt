///|
fn vec(u : Double) -> Vector? {
  Some({ east_m_s: u, north_m_s: -u, })
}

///|
test "a regional grid crosses the date line without opening a global wrap" {
  let data = Array::makei(8, i => vec(i.to_double()))
  let times = [0.0, 900.0]
  let f = Field::new(179, -1, 2, 2, 2, 2, times, data)
  times[0] = 99
  data[0] = None
  for lon in [180.0, -180.0] {
    let v = f.sample(lon, 0, 450).unwrap()
    assert_eq(v.east_m_s, 3.5)
    assert_eq(v.north_m_s, -3.5)
  }
  assert_eq(f.sample(-179, 1, 900).unwrap().east_m_s, 7.0)
  assert_true(f.sample(0, 0, 450) is None)
  assert_true(f.sample(179, 0, -1) is None)
  assert_true(f.sample(179, 0, 901) is None)
}

///|
test "global interpolation joins the final column to the first and keeps exact missing edges" {
  let g = Field::new(
    0,
    -1,
    90,
    2,
    4,
    2,
    [0],
    [vec(0), None, vec(2), vec(3), None, None, None, None],
    periodic=true,
  )
  assert_eq(g.sample(-45, -1, 25).unwrap().east_m_s, 1.5)
  assert_eq(g.sample(360, -1, -1).unwrap().east_m_s, 0.0)
  assert_true(g.sample(0, 0, 0) is None)
  assert_true(g.sample(1, -1, 0) is None)
  assert_true(g.sample(0, 90, 0) is None)
}

///|
test "no blending across missing times and no extrapolation" {
  let g = Field::new(
    0,
    0,
    1,
    1,
    2,
    2,
    [0, 2, 11],
    Array::makei(12, i => if i == 4 { None } else { vec(i.to_double()) }),
  )
  assert_true(g.sample(0, 0, 0) is Some(_) && g.sample(0, 0, 11) is Some(_))
  for t in [0.1, 2.0, 10.9] {
    assert_true(g.sample(0, 0, t) is None)
  }
  assert_eq(g.sample(1, 1, 6.5).unwrap().east_m_s, 9.0)
}

///|
test "bad shapes, duplicate time and invalid numeric data fail" {
  for
    g in [
      () => Field::new(0, 0, 180, 1, 3, 2, [0], Array::make(6, None)),
      () => {
        Field::new(0, 0, 1, 1, 2, 2, [0], Array::make(4, None), periodic=true)
      },
      () => Field::new(0, 0, 1, 1, 2, 2, [1, 1], Array::make(8, None)),
      () => Field::new(0, 0, 1, 1, 2, 2, [0], Array::make(4, vec(0.0 / 0.0))),
      () => Field::new(0, 0, 1, 1, 2147483647, 2147483647, [0], []),
      () => parse_grid("{}"),
    ] {
    assert_true((Some(g()) catch { _ => None }) is None)
  }
}

///|
test "compact input preserves real zeros and missing values" {
  let f = parse_grid(
    (
      #|{"west":0,"south":0,"dx":1,"dy":1,"nx":2,"ny":2,"periodic":false,"times_s":[0],"cells":[[0,1],[0,0],null,[1,0]]}
    ),
  )
  assert_eq(f.sample(1, 0, 0).unwrap().north_m_s, 0.0)
  assert_true(f.sample(0, 1, 0) is None)
}
