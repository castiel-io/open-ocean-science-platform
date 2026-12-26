///|
test "a partially observed layer has a numeric crossing and explicit nulls" {
  let s : Array[@oxygen.Sample?] = [
    Some({ index: 2, depth_m: 10, oxygen_mg_l: 3, }),
    Some({ index: 5, depth_m: 30, oxygen_mg_l: 1, }),
  ]
  let c = @oxygen.hypoxia(s).unwrap()
  let output = segment(c[0])
  assert_true(
    output
    is {
      "layers": [{ "top_m": 20, "bottom_m": Null, "thickness_m": Null, .. }],
      ..
    },
  )
}
