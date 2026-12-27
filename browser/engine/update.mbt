///|
#export_name("startCacheEdit")
pub fn start_cache_edit(
  trailer : Bytes,
  directory : Bytes,
  body_size : Int32,
  upsert : FixedArray[String],
  remove : FixedArray[String],
  ready : (FixedArray[Int32], (Bytes) -> Bool, () -> Bool) -> Unit,
  splice : (Int32, Int32, Bytes) -> Unit,
  report : (Int32, Int32, Int32, Int32, Int32) -> Unit,
) -> Bool {
  let cache = @catalog.Cache::open(trailer, directory, body_size) catch {
    _ => return false
  }
  let update = cache.update(
    Array::from_fixed_array(upsert),
    Array::from_fixed_array(remove),
  ) catch {
    _ => return false
  }
  fn push(data : Bytes) -> Bool {
    update.push(data) catch {
      _ => return false
    }
    true
  }
  fn finish() -> Bool {
    let changes = update.finish() catch { _ => return false }
    for piece in changes.edits {
      splice(piece.offset, piece.size, piece.data)
    }
    report(
      changes.scanned,
      changes.inserted,
      changes.replaced,
      changes.removed,
      changes.unchanged,
    )
    true
  }
  let spans = []
  for span in update.spans() {
    spans.push(span.offset)
    spans.push(span.size)
  }
  ready(FixedArray::from_array(spans), push, finish)
  true
}
