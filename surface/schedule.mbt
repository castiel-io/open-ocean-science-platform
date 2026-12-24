///|
/// The host owns data, I/O and cancellation. Each call describes one
/// snapshot for a single data source and sample resolution.
fn cache_keys(input : Json?, seen : Map[String, Bool]) -> Array[Tile] raise {
  guard input is Some(Array(values)) && values.length() + seen.length() <= 2048 else {
    fail("Expected at most 2048 resident and pending keys in total.")
  }
  let out = []
  for value in values {
    guard value is Object(f) && f.length() == 3 else {
      fail("Expected level, x and y only.")
    }
    let key = Tile::new(natural(f, "level"), natural(f, "x"), natural(f, "y"))
    guard !seen.contains(key.id()) else { fail("Duplicate cache key.") }
    seen[key.id()] = true
    out.push(key)
  }
  out
}

///|
/// Prefer larger targets. Break ties independently of the input order.
fn cache_priority(a : VisibleTile, b : VisibleTile) -> Int32 {
  if a.span_px == b.span_px && a.tile.level != b.tile.level {
    a.tile.level.compare(b.tile.level)
  } else {
    priority((a.tile, a.span_px), (b.tile, b.span_px))
  }
}

///|
/// The best available source covers the whole target. Clip and resample
/// it to the target bounds before using that target's stitch flags.
fn source_for(tile : Tile, loaded : Map[String, Bool]) -> Tile? {
  let mut t = tile
  while !loaded.contains(t.id()) {
    guard t.parent() is Some(p) else { return None }
    t = p
  }
  Some(t)
}

///|
/// Reserve at most two slots per visible target: either an exact hit,
/// or one ancestor (resident or requested root) plus the exact request.
/// Existing in-flight work still needed by this view is reused first.
fn schedule_tiles(
  selection : Selection,
  capacity : Int32,
  max_loads : Int32,
  max_pending : Int32,
  resident : Array[Tile],
  pending : Array[Tile],
) -> Json {
  let loaded = Map([])
  let inflight = Map([])
  for t in resident {
    loaded[t.id()] = true
  }
  for t in pending {
    inflight[t.id()] = true
  }
  let pinned = Map([])
  let keep : Array[Json] = []
  let roots = []
  let missing = []
  let coverage : Array[Json] = []
  let mut exact = 0
  let mut covered = 0
  let targets = selection.tiles.copy()
  targets.sort_by(cache_priority)
  for item in targets {
    let t = item.tile
    let source = source_for(t, loaded)
    if source is Some(s) {
      covered += 1
      if !pinned.contains(s.id()) {
        pinned[s.id()] = true
        keep.push(s.key())
      }
      if s.level == t.level {
        exact += 1
      } else {
        missing.push(t)
      }
    } else {
      let mut root = t
      while root.parent() is Some(p) {
        root = p
      }
      roots.push(root)
      missing.push(t)
    }
    coverage.push({
      "tile": t.key(),
      "stitch": Json(item.stitch),
      "source": match source {
        Some(s) => s.key()
        None => Json::null()
      },
    })
  }
  // A cold start prioritizes broad root coverage over detail. Multiple
  // uncovered targets can share a root; a target can itself be a root.
  roots.append(missing)
  let wanted = Map([])
  let retained = Map([])
  let wait : Array[Json] = []
  let fresh = []
  for t in roots {
    let k = t.id()
    if wanted.contains(k) {
      continue
    }
    wanted[k] = true
    if inflight.contains(k) {
      if wait.length() < max_pending {
        wait.push(t.key())
        retained[k] = true
      }
    } else {
      fresh.push(t)
    }
  }
  let cancel : Array[Json] = []
  for t in pending {
    if !retained.contains(t.id()) {
      cancel.push(t.key())
    }
  }
  let load : Array[Json] = []
  for t in fresh {
    if load.length() >= max_loads ||
      load.length() + wait.length() >= max_pending {
      break
    }
    load.push(t.key())
  }
  let reserved = wait.length() + load.length()
  let evict : Array[Json] = []
  // Touch visible sources first. Keep unused entries in their prior
  // most-recently-used order until the remaining capacity is exhausted.
  for t in resident {
    if pinned.contains(t.id()) {
      continue
    }
    if keep.length() + reserved < capacity {
      keep.push(t.key())
    } else {
      evict.push(t.key())
    }
  }
  {
    "kind": "schedule",
    "checks": Json(selection.checks),
    "keep": Json::array(keep),
    "evict": Json::array(evict),
    "load": Json::array(load),
    "wait": Json::array(wait),
    "cancel": Json::array(cancel),
    "coverage": Json::array(coverage),
    "covered": Json(covered),
    "exact": Json(exact),
    "used": Json(keep.length() + reserved),
    "queued": Json(wanted.length() - reserved),
  }
}

///|
fn schedule_request(fields : Map[String, Json]) -> Json raise {
  keys(fields, [
    "view", "resident", "pending", "capacity", "max_loads", "max_pending",
  ])
  let capacity = natural(fields, "capacity")
  let max_loads = natural(fields, "max_loads")
  let max_pending = natural(fields, "max_pending")
  guard capacity >= 16 &&
    capacity <= 2048 &&
    max_loads <= 64 &&
    max_pending >= 1 &&
    max_pending <= 128 else {
    fail("Invalid cache or loading budget.")
  }
  guard fields.get("view") is Some(Object(view)) &&
    view.get("op") is Some(String("view")) else {
    fail("Expected a surface view request.")
  }
  let limit = if view.contains("max_tiles") {
    natural(view, "max_tiles")
  } else {
    256
  }
  guard limit >= 8 && limit <= 1024 else { fail("Invalid view tile budget.") }
  let seen = Map([])
  let resident = cache_keys(fields.get("resident"), seen)
  let pending = cache_keys(fields.get("pending"), seen)
  let request = view.copy()
  request["max_tiles"] = Json(limit.min(capacity / 2))
  schedule_tiles(
    view_request(request),
    capacity,
    max_loads,
    max_pending,
    resident,
    pending,
  )
}
