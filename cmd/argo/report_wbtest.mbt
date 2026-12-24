///|
test "omitted and invalid atlas arguments are distinct" {
  assert_true(optional_atlas(None) is None)
  for arg in [[""], ["a", "b"]] {
    let rejected = try {
      ignore(optional_atlas(Some(arg)))
      false
    } catch {
      @pipeline.Invalid(_) => true
      _ => false
    }
    assert_true(rejected)
  }
}
