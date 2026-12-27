///|
#export_name("createCache")
pub fn create_cache(
  ready : ((Bytes) -> Bool, () -> Bool) -> Unit,
  emit : (Bytes) -> Unit,
) -> Bool {
  let builder = @catalog.CacheBuilder::new(emit) catch { _ => return false }
  fn push(bytes : Bytes) -> Bool {
    builder.push(bytes) catch {
      _ => return false
    }
    true
  }
  fn finish() -> Bool {
    builder.finish() catch {
      _ => return false
    }
    true
  }
  ready(push, finish)
  true
}

///|
#export_name("cacheDirectorySize")
pub fn cache_directory_size(trailer : Bytes) -> Int32 {
  @catalog.cache_directory_size(trailer) catch {
    _ => -1
  }
}

///|
#export_name("openCacheIndex")
pub fn open_cache_index(
  trailer : Bytes,
  directory : Bytes,
  body_size : Int32,
  publish : (
    Int32,
    Int32,
    (
      FixedArray[String],
      FixedArray[String],
      (FixedArray[Int32], (Bytes) -> Bool, () -> Bool) -> Unit,
      (String) -> Unit,
    ) -> Bool,
  ) -> Unit,
) -> Bool {
  let cache = @catalog.Cache::open(trailer, directory, body_size) catch {
    _ => return false
  }
  fn plan(
    names : FixedArray[String],
    values : FixedArray[String],
    ready : (FixedArray[Int32], (Bytes) -> Bool, () -> Bool) -> Unit,
    emit : (String) -> Unit,
  ) -> Bool {
    guard filters(names, values) is Some(options) else { return false }
    let query = cache.query(options) catch { _ => return false }
    fn push(bytes : Bytes) -> Bool {
      query.push(bytes) catch {
        _ => return false
      }
      true
    }
    fn finish() -> Bool {
      let result = query.finish() catch { _ => return false }
      result.report(emit)
      true
    }
    let spans = []
    for span in query.spans() {
      spans.push(span.offset)
      spans.push(span.size)
    }
    ready(FixedArray::from_array(spans), push, finish)
    true
  }
  publish(cache.total, cache.blocks, plan)
  true
}
