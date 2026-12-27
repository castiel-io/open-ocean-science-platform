///|
test "bearings enable the default science path and respect explicit settings" {
  assert_eq(bearing("0"), 0.0)
  assert_eq(bearing("360"), 360.0)
  assert_eq(bearing("27.5"), 27.5)
  assert_true(select_path(None, None) is None)
  let s = select_path(None, Some(0.0)).unwrap()
  assert_eq((s.top_m, s.bottom_m, s.angle_deg), (10.0, 1000.0, 2.0))
  let custom = select_path(Some(settings("7,70,3.5")), Some(122)).unwrap()
  assert_eq((custom.top_m, custom.bottom_m, custom.angle_deg), (7.0, 70.0, 3.5))
  for text in ["", "-0.01", "360.01", "NaN", "inf", "north", "1,2"] {
    let rejected = try {
      ignore(bearing(text))
      false
    } catch {
      Invalid(_) => true
      _ => false
    }
    assert_true(rejected)
  }
}

///|
test "missing atlas and invalid bearings fail before any input or output" {
  for value in [0.0, -1.0, 360.1, 0.0 / 0.0, 1.0 / 0.0] {
    let mut touched = false
    let rejected = try {
      run(
        1,
        _ => {
          touched = true
          b""
        },
        None,
        levels=false,
        compare=false,
        bearing_deg=Some(value),
        emit=_ => touched = true,
      )
      false
    } catch {
      Invalid(_) => true
      _ => false
    }
    assert_true(rejected && !touched)
  }
}

///|
fn projected_fixture() -> (@reader.Profile, @changes.Cast) {
  let levels : Array[@reader.Level] = []
  let parcels : Array[@seawater.Parcel] = []
  for (index, p_dbar, t) in [(0, 0.0, 18.0), (2, 40.0, 4.0), (3, 70.0, 20.0)] {
    levels.push({
      index,
      p_dbar,
      t90_c: t,
      sp: 34,
      p_error: 1,
      t_error: 0.01,
      sp_error: 0.01,
    })
    parcels.push({ level: index, p_dbar, sa_g_kg: 35, ct_c: t, })
  }
  let p : @reader.Profile = {
    wmo: "1234567",
    cycle: 5,
    index: 1,
    direction: "A",
    scheme: "Secondary sampling",
    mode: "D",
    lat: 0,
    lon: 0,
    juld: 28000,
    position_qc: 1,
    time_qc: 8,
    status: "included",
    slots: 4,
    levels,
    rejected: [{ index: 1, reason: "qc", }],
  }
  let c : @changes.Cast = {
    wmo: p.wmo,
    cycle: p.cycle,
    profile: p.index,
    direction: p.direction,
    primary: false,
    time_qc: p.time_qc,
    lon: p.lon,
    lat: p.lat,
    section: @seawater.Section::new(parcels, p.lat).unwrap(),
  }
  (p, c)
}

///|
test "projection preserves original levels and ray stops without changing science" {
  let (p, c) = projected_fixture()
  let s = settings("1,60,3")
  let base = prepare(p, c, s, None)
  assert_true(base.projection is None)
  let extended = prepare(p, c, s, Some(90))
  assert_eq(base.science, extended.science)
  let projected = extended.projection.unwrap()
  guard profile_3d(p, projected)
    is {
      "kind": String("profile3d"),
      "radius_m": Number(6371000, ..),
      "levels": Array(items),
      ..
    } else {
    fail("profile")
  }
  assert_eq(items.length(), 3)
  assert_true(
    items[0]
    is {
      "level": Number(0, ..),
      "x_m": Number(6371000, ..),
      "connected_to_previous": False,
      ..
    },
  )
  assert_true(
    items[1]
    is {
      "level": Number(2, ..),
      "connected_to_previous": False,
      "sp": Number(34, ..),
      "sa_g_kg": Number(35, ..),
      "ct_c": Number(4, ..),
      ..
    },
  )
  assert_true(
    items[2] is { "level": Number(3, ..), "connected_to_previous": True, .. },
  )
  let track = projected.track.unwrap()
  let ray = ray_3d(p, projected, track)
  assert_true(
    ray
    is {
      "kind": String("ray3d"),
      "cycle": Number(5, ..),
      "source_level": Number(2, ..),
      "bearing_deg": Number(90, ..),
      "angle_deg": Number(3, ..),
      "ray_cycle": Null,
      ..
    },
  )
  assert_true(
    ray
    is {
      "upper": {
        "stop": String("gap"),
        "vertices": Array(
          [{ "range_m": Number(0, ..), "time_s": Number(0, ..), .. }],
        ),
        ..
      },
      "lower": { "stop": String("turn"), .. },
      ..
    },
  )
  let lines = []
  emit_projection(p, { ..projected, track: None, }, line => lines.push(line))
  assert_eq(lines.length(), 1)
}
