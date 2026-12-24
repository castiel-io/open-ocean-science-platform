///|
test "depth window and launch angle are validated independently" {
  let choice = settings("0,12000,0.1")
  assert_eq(choice.bottom_m, 12000.0)
  assert_eq(settings("10,700,10").angle_deg, 10.0)
  for
    bad in [
      "", "0,1", "-1,10,1", "1,1,1", "5,3,1", "0,12001,1", "0,10,0", "0,10,11", "NaN,10,1",
      "0,inf,2", "0,10,1,2",
    ] {
    let rejected = try {
      ignore(settings(bad))
      false
    } catch {
      _ => true
    }
    assert_true(rejected)
  }
}

///|
test "no atlas means no science output and no attempt to read input" {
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
      science=Some(settings("10,1000,2")),
      emit=_ => touched = true,
    )
    false
  } catch {
    Invalid(_) => true
    _ => false
  }
  assert_true(rejected && !touched)
}

///|
test "incomplete paths and missing layers have explicit JSON nulls" {
  assert_true(
    layer(None) is Null && rays(None) is Null && transit(None) is Null,
  )
  let b : @acoustics.RayBranch = {
    stop: Gap,
    endpoint: { depth_m: 40, range_m: 0, time_s: 0, },
    vertices: [],
  }
  assert_true(branch(b) is { "stop": String("gap"), .. })
}
