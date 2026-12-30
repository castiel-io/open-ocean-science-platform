///|
fn stream(speed : Double) -> @currents.Field raise {
  let v : @currents.Vector = { east_m_s: speed, north_m_s: 0, }
  @currents.Field::new(
    0,
    -2,
    90,
    4,
    4,
    2,
    [0],
    Array::make(8, Some(v)),
    periodic=true,
  )
}

///|
fn release() -> Release {
  {
    start: { lon: 179.99, lat: 0, },
    time_s: 0,
    run: { steps: 24, dt_s: 600, diffusivity_m2_s: 0, seed: 47, },
  }
}

///|
fn parcel() -> Oil {
  {
    mass_kg: 100,
    wind: { east_m_s: 5, north_m_s: 0, },
    windage: 0.02,
    evaporation_h: 0.1,
    entrainment_h: 0.3,
  }
}

///|
fn sphere() -> Sphere {
  {
    diameter_um: 50,
    density: 1200,
    water_density: 1025,
    viscosity_pa_s: 0.001,
  }
}

///|
test "concurrent oil losses conserve mass, with wind displacement across the date line" {
  let result = oil(stream(0.4), release(), parcel())
  assert_eq(result.budgets.length(), 25)
  for i, row in result.budgets {
    let time = i.to_double() * 600
    let x = result.track.points[i].lon - 179.99
    let d = (if x < -180 { x + 360 } else { x }) *
      @globe.RADIUS_M *
      @math.PI /
      180
    assert_true((d - 0.5 * time).abs() < 1.0e-6)
    assert_true(
      (row.surface_kg + row.evaporated_kg + row.entrained_kg - 100).abs() <
      1.0e-10,
    )
    assert_true((row.evaporated_kg * 3 - row.entrained_kg).abs() < 1.0e-10)
  }
  assert_true(
    (result.budgets[24].surface_kg - 20.18965179946554).abs() < 1.0e-10,
  )
}

///|
test "a conservative parcel and invalid loss rates" {
  let result = oil(stream(0), release(), {
    ..parcel(),
    evaporation_h: 0,
    entrainment_h: 0,
  })
  assert_eq(result.budgets[24].surface_kg, 100.0)
  assert_eq(result.budgets[24].entrained_kg, 0.0)
  for
    bad in [
      { ..parcel(), windage: 1, },
      { ..parcel(), mass_kg: 0, },
      { ..parcel(), entrainment_h: -1, },
    ] {
    assert_true(
      (Some(oil(stream(0), release(), bad)) catch { _ => None }) is None,
    )
  }
}

///|
test "the spherical mean and quantiles work across the date line" {
  let p = [-179.0, 179.0, -178.0, 178.0].map(lon => {
    @globe.project(lon, 0, 0).unwrap()
  })
  let s = distribution(p).unwrap()
  assert_true((s.center.lon.abs() - 180).abs() < 1.0e-10)
  assert_true((s.r50_m - @globe.RADIUS_M * @math.PI / 180).abs() < 1.0e-7)
  assert_true((s.r90_m - 2 * s.r50_m).abs() < 1.0e-7)
  assert_true(distribution([p[0]]) is None)
  assert_true(distribution([p[0], @globe.project(1, 0, 0).unwrap()]) is None)
}

///|
test "frozen velocity perturbations remain deterministic and distinguishable from diffusion" {
  let config : Uncertainty = { members: 16, start_sd_m: 0, bias_sd_m_s: 0.1, }
  let a = ensemble(stream(0), release(), config)
  let b = ensemble(stream(0), release(), config)
  assert_eq(a.complete, 16)
  assert_true(a.spread.unwrap().r90_m > 0)
  for i, row in a.members {
    assert_eq(row.endpoint.lon, b.members[i].endpoint.lon)
    let y = row.endpoint.lat * @globe.RADIUS_M * @math.PI / 180
    assert_true((y - row.bias.north_m_s * 14400).abs() < 1.0e-7)
  }
  let still = ensemble(stream(0), release(), { ..config, bias_sd_m_s: 0, })
  assert_true(still.spread.unwrap().rms_m < 1.0e-7)
}

///|
test "incomplete members and lost parcels are retained without fictitious endpoints" {
  let mask = @currents.Field::new(
    179,
    -1,
    2,
    2,
    2,
    2,
    [0],
    Array::make(4, None),
  )
  let config : Uncertainty = { members: 12, start_sd_m: 0, bias_sd_m_s: 0, }
  let c = ensemble(mask, release(), config)
  assert_true(c.no_data == 12 && c.complete == 0 && c.spread is None)
  let lost = oil(mask, release(), parcel())
  assert_eq(lost.budgets.length(), 1)
  assert_eq(lost.track.status, "no_data")
  let stopped = plastic(mask, release(), sphere(), 1, 2)
  assert_true(!stopped.deposited && stopped.track.elapsed_s == 0)
  for
    bad in [
      { ..config, members: 1, },
      { ..config, bias_sd_m_s: -2, },
      { ..config, members: 4097, },
    ] {
    assert_true(
      (Some(ensemble(mask, release(), bad)) catch { _ => None }) is None,
    )
  }
}

///|
test "Stokes velocity scales with squared diameter and reverses with density" {
  let w = settling(sphere())
  let small = settling({ ..sphere(), diameter_um: 25, })
  let light = settling({ ..sphere(), density: 850, })
  assert_eq(w.down_m_s, 4 * small.down_m_s)
  assert_eq(w.down_m_s, -light.down_m_s)
  assert_true(w.reynolds > 0 && w.reynolds <= 0.1)
  for
    bad in [
      { ..sphere(), diameter_um: 500, },
      { ..sphere(), density: 0, },
      { ..sphere(), viscosity_pa_s: 0, },
    ] {
    assert_true((Some(settling(bad)) catch { _ => None }) is None)
  }
}

///|
test "bottom contact occurs between steps and arrests horizontal motion" {
  let r = plastic(stream(1), release(), sphere(), 1, 4)
  // Equate buoyant weight to Stokes drag on a sphere of radius 25 µm.
  // The density contrast is 175 kg/m³ and the viscosity is 0.001 Pa s.
  let radius = 25.0e-6
  let weight = 175.0 * 9.80665 * 4.0 * @math.PI * radius * radius * radius / 3
  let speed = weight / (6.0 * @math.PI * 0.001 * radius)
  assert_true((r.settling.down_m_s - speed).abs() < 1.0e-14)
  let t = 3.0 / speed
  assert_true(r.deposited && r.dt_s < 600)
  assert_true((t - r.track.elapsed_s).abs() < 1.0e-8)
  let last = r.depths_m.length() - 1
  assert_eq(r.depths_m[last], 4.0)
  let d = (r.track.points[last].lon + 180.01) * @globe.RADIUS_M * @math.PI / 180
  assert_true((d - t).abs() < 1.0e-6)
  let initial = plastic(stream(1), release(), sphere(), 4, 4)
  assert_true(initial.deposited && initial.track.elapsed_s == 0)
}

///|
test "floating particles remain mobile and neutral particles keep their depth" {
  let g = stream(0.5)
  let up = plastic(g, release(), { ..sphere(), density: 850, }, 1, 4)
  assert_true(
    !up.deposited && up.depths_m[24] == 0 && up.track.elapsed_s == 14400,
  )
  assert_true(up.track.points[23].lon != up.track.points[24].lon)
  let suspended = plastic(g, release(), { ..sphere(), density: 1025, }, 1, 4)
  assert_true(!suspended.deposited && suspended.depths_m[24] == 1)
  assert_true(
    (Some(plastic(g, release(), sphere(), 5, 4)) catch { _ => None }) is None,
  )
}
