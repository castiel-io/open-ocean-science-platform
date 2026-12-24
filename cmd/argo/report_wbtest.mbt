///|
test "a missing atlas and altered text cannot supply an anomaly" {
  assert_eq(verified(b"modified", "bad"), "")
  assert_eq(
    verified(
      b"abc", "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
    ),
    "abc",
  )
  let rejected = try {
    ignore(read_atlas(""))
    false
  } catch {
    _ => true
  }
  assert_true(rejected)
}
