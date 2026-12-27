///|
test "the nonrotating limit propagates phase and energy at the modal speed" {
  let r = dispersion(36, 200, 2, 0, 0.01)
  guard r
    is {
      "period_h": Number(t, ..),
      "phase_m_s": Number(v, ..),
      "group_m_s": Number(u, ..),
      ..
    } else {
    fail("band")
  }
  assert_true(
    (t - 5).abs() < 1.0e-12 &&
    (v - 2).abs() < 1.0e-12 &&
    (u - 2).abs() < 1.0e-12,
  )
}

///|
test "rotation separates phase and group speeds independently of hemisphere" {
  let a = dispersion(100, 500, 1.5, 1.0e-4, 0.002)
  let b = dispersion(100, 500, 1.5, -1.0e-4, 0.002)
  assert_eq(a.stringify(), b.stringify())
  guard a
    is {
      "phase_m_s": Number(v, ..),
      "group_m_s": Number(u, ..),
      "omega_rad_s": Number(w, ..),
      "k_rad_m": Number(k, ..),
      ..
    } else {
    fail("speed")
  }
  assert_true(u < 1.5 && v > 1.5 && (u * v - 2.25).abs() < 1.0e-12)
  assert_true((w * w - 2.25 * k * k - 1.0e-8).abs() < 1.0e-20)
}

///|
test "the long-wave screen and shared superinertial band are independent" {
  assert_true(dispersion(4, 200, 1, 0, 0.01) is { "status": String("ok"), .. })
  assert_true(
    dispersion(3.99, 200, 1, 0, 0.01)
    is { "status": String("short_wave"), "phase_m_s": Null, .. },
  )
  assert_true(
    dispersion(4, 200, 1, 0, 0.0001)
    is { "status": String("outside_band"), "group_m_s": Null, .. },
  )
  assert_true(
    dispersion(100, 200, 1, 0.0001, 0.0001)
    is { "status": String("outside_band"), .. },
  )
  for raw in ["0", "1,1", "5,4", "NaN", "10000.1", "1e100"] {
    assert_true((Some(wavelengths(raw)) catch { _ => None }) is None)
  }
}

///|
test "modal dispersion is opt-in and accompanies every resolved mode" {
  let p = mock_profile("12345", 1, 35)
  let w = wave_settings("10,70,2")
  let c = Some(site_cast(p))
  let plain = wave_row(p, c, w)
  let extra = wave_row(p, c, w, lengths=[0.1, 20])
  guard plain is { "modes": Array([Object(old), _]), .. } else {
    fail("old modes")
  }
  assert_false(old.contains("dispersion"))
  guard extra is { "modes": Array(rows), .. } else { fail("modes") }
  for row in rows {
    assert_true(
      row
      is {
        "dispersion": Array(
          [
            { "status": String("short_wave"), .. },
            { "status": String("ok"), .. },
          ],
        ),
        ..
      },
    )
  }
}
