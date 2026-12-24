///|
/// Each query owns its scanner, including when several reads interleave.
/// The host drives the stream. No output is published until finish succeeds.
#export_name("openIndex")
pub fn open_index(
  names : Array[String],
  values : Array[String],
  ready : ((Bytes) -> Bool, () -> Bool) -> Unit,
  emit : (String) -> Unit,
) -> Bool {
  guard names.length() == values.length() else { return false }
  let options : Map[String, String] = Map([])
  for i, key in names {
    guard !options.contains(key) else { return false }
    options[key] = values[i]
  }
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
