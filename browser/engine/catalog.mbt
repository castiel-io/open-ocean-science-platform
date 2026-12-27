///|
fn filters(
  names : FixedArray[String],
  values : FixedArray[String],
) -> Map[String, String]? {
  guard names.length() == values.length() else { return None }
  let options : Map[String, String] = Map([])
  for i, key in names {
    guard !options.contains(key) else { return None }
    options[key] = values[i]
  }
  Some(options)
}

///|
/// Each query owns its scanner, including when several reads interleave.
/// The host drives the stream. No output is published until finish succeeds.
#export_name("openIndex")
pub fn open_index(
  names : FixedArray[String],
  values : FixedArray[String],
  ready : ((Bytes) -> Bool, () -> Bool) -> Unit,
  emit : (String) -> Unit,
) -> Bool {
  guard filters(names, values) is Some(options) else { return false }
  let scanner = @catalog.from_options(options) catch { _ => return false }
  fn push(bytes : Bytes) -> Bool {
    scanner.push(bytes) catch {
      _ => return false
    }
    true
  }
  fn finish() -> Bool {
    let result = scanner.finish() catch { _ => return false }
    result.report(emit)
    true
  }
  ready(push, finish)
  true
}

///|
/// Publish only a complete grid, along with a snapshot of its row counts.
#export_name("openGrid")
pub fn open_grid(
  ready : ((Bytes) -> Bool, () -> Bool) -> Unit,
  publish : (
    Int32,
    Int32,
    FixedArray[Int32],
    (FixedArray[String], FixedArray[String], (String) -> Unit) -> Bool,
  ) -> Unit,
) -> Bool {
  let builder = @catalog.GridBuilder::new() catch { _ => return false }
  fn push(bytes : Bytes) -> Bool {
    builder.push(bytes) catch {
      _ => return false
    }
    true
  }
  fn finish() -> Bool {
    let grid = builder.finish() catch { _ => return false }
    fn query(
      names : FixedArray[String],
      values : FixedArray[String],
      emit : (String) -> Unit,
    ) -> Bool {
      guard filters(names, values) is Some(options) else { return false }
      let hits = grid.query(options) catch { _ => return false }
      hits.report(emit)
      true
    }
    publish(
      grid.total,
      grid.unlocated,
      FixedArray::from_array(grid.counts()),
      query,
    )
    true
  }
  ready(push, finish)
  true
}
