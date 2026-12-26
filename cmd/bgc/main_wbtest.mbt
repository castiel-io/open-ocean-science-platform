///|
test "a partially observed layer has a numeric crossing and explicit nulls" {
  let s : Array[@oxygen.Sample?] = [
    Some({ index: 2, depth_m: 10, oxygen_mg_l: 3, }),
    Some({ index: 5, depth_m: 30, oxygen_mg_l: 1, }),
  ]
  let c = @oxygen.structure(
    s.map(p => {
      p.map(sample => { sample, ct_c: 12, sigma0_kg_m3: sample.depth_m, })
    }),
  ).unwrap()
  let output = segment(c[0])
  assert_true(
    output
    is {
      "thermocline": Null,
      "pycnocline": {
        "mid_m": 20,
        "hypoxic": false,
        "minimum_offset_m": 10,
        ..
      },
      "layers": [{ "top_m": 20, "bottom_m": Null, "thickness_m": Null, .. }],
      ..
    },
  )
}
