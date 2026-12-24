///|
test "homogeneous stratification reproduces eight rigid-lid sine modes" {
  let water : Array[Layer] = [{ top_m: 100, bottom_m: 1100, n2: 1.0e-4, }]
  let s = solve(water, -30, 8).unwrap()
  assert_true((s.coriolis_s_inv + 7.292115e-5).abs() < 1.0e-15)
  assert_eq(s.min_n_rad_s, 0.01)
  assert_eq(s.max_n_rad_s, 0.01)
  for m in s.modes {
    let wave = m.order.to_double() * @math.PI
    assert_true((m.speed_m_s - 10.0 / wave).abs() < 1.0e-11)
    let mut peak = 0.0
    for i in 0..<65 {
      peak = peak.max(@math.sin(wave * i.to_double() / 64).abs())
    }
    for i, d in m.displacement {
      assert_true(
        (d - @math.sin(wave * i.to_double() / 64) / peak).abs() < 1.0e-10,
      )
    }
  }
}

///|
test "matching phase thickness preserves speeds and rescales the derivative at interfaces" {
  let s = solve(
    [
      { top_m: 0, bottom_m: 100, n2: 4.0e-4, },
      { top_m: 100, bottom_m: 300, n2: 1.0e-4, },
    ],
    0,
    6,
  ).unwrap()
  assert_eq(s.coriolis_s_inv, 0.0)
  for m in s.modes {
    assert_true(
      (m.speed_m_s - 4.0 / (@math.PI * m.order.to_double())).abs() < 1.0e-11,
    )
  }
  let second = s.modes[1].displacement
  assert_true(
    (second[32] + @math.sin(@math.PI * 0.25) / @math.sin(@math.PI * 0.5078125)).abs() <
    1.0e-9,
  )
}

///|
test "a displaced interface satisfies the exact two-layer determinant" {
  let s = solve(
    [
      { top_m: 0, bottom_m: 120, n2: 1.0e-4, },
      { top_m: 120, bottom_m: 200, n2: 9.0e-4, },
    ],
    65,
    8,
  ).unwrap()
  let mut prev = 100.0
  for m in s.modes {
    let a = 1.2 / m.speed_m_s
    let b = 2.4 / m.speed_m_s
    assert_true(
      (3.0 * @math.sin(a) * @math.cos(b) + @math.cos(a) * @math.sin(b)).abs() <
      1.0e-10,
    )
    assert_true(m.speed_m_s < prev)
    prev = m.speed_m_s
  }
}

///|
test "unstable and discontinuous columns, missing coverage and unbounded orders fail" {
  let l : Layer = { top_m: 0, bottom_m: 100, n2: 0.01, }
  let nan = 0.0 / 0.0
  for
    water in [
      [],
      [{ ..l, n2: -1, }],
      [{ ..l, n2: 0, }],
      [{ ..l, n2: nan, }],
      [{ ..l, top_m: 100, }],
      [l, { ..l, top_m: 101, bottom_m: 200, }],
      [l, l],
    ] {
    assert_true(solve(water, 45, 1) is None)
  }
  assert_true(solve([l], 91, 2) is None)
  assert_true(solve([l], 0, 0) is None)
  assert_true(solve([l], 0, 9) is None)
}
