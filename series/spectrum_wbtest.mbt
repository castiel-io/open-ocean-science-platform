///|
test "WPM moments use bandwidth, ignore noise and locate the density peak" {
  let values : Array[Double?] = Array::make(47, Some(0))
  values[0] = Some(900)
  let calm = wave_moments(values).unwrap()
  assert_eq(calm.hm0, 0.0)
  assert_eq(calm.tm02, None)
  assert_eq(calm.peak_hz, None)
  values[0] = None
  values[13] = Some(4)
  values[14] = Some(2)
  values[39] = Some(1)
  values[40] = Some(3)
  let s = wave_moments(values).unwrap()
  assert_true((s.m0 - 0.11).abs() < 1.0e-12)
  assert_eq(s.peak_hz, Some(0.0925))
  values[39] = Some(4)
  let tie = wave_moments(values).unwrap()
  assert_eq(tie.peak_hz, None)
  assert_eq(tie.peaks_hz, [0.0925, 0.35])
  values[43] = None
  assert_true(wave_moments(values) is None)
}

///|
test "a single frequency has equal mean and peak periods" {
  let v : Array[Double?] = Array::make(47, Some(0))
  v[14] = Some(25)
  let s = wave_moments(v).unwrap()
  assert_eq(s.hm0, 2.0)
  assert_true((s.tm01.unwrap() - 10).abs() < 1.0e-10)
  assert_true((s.tm02.unwrap() - 10).abs() < 1.0e-10)
  assert_true(wave_moments([]) is None)
  rejects(() => ignore(spectral_records("#YY MM DD hh mm .0200", false)))
}
