///|
/// For compact examples. Use Field::new directly for full-size arrays.
pub fn parse_grid(text : String) -> Field raise {
  guard text.length() <= 1048576 else { fail("Grid text too long.") }
  let doc = parse_bounded(text)
  guard doc
    is {
      "west": Number(west, ..),
      "south": Number(south, ..),
      "dx": Number(dx, ..),
      "dy": Number(dy, ..),
      "nx": Number(nx, ..),
      "ny": Number(ny, ..),
      "periodic": periodic,
      "times_s": Array(ts),
      "cells": Array(data),
      ..
    } &&
    doc is Object(f) &&
    (periodic is True || periodic is False) &&
    f.length() == 9 &&
    nx >= 2 &&
    ny >= 2 &&
    nx <= 4194304 &&
    ny <= 4194304 &&
    nx.floor() == nx &&
    ny.floor() == ny else {
    fail("Invalid grid.")
  }
  let times = []
  let cells : Array[Vector?] = []
  for t in ts {
    guard t is Number(time, ..) else { fail("Invalid time.") }
    times.push(time)
  }
  for x in data {
    match x {
      Null => cells.push(None)
      Array([Number(east_m_s, ..), Number(north_m_s, ..)]) =>
        cells.push(Some({ east_m_s, north_m_s, }))
      _ => fail("Expected a current pair or null.")
    }
  }
  Field::new(
    west,
    south,
    dx,
    dy,
    nx.to_int(),
    ny.to_int(),
    times,
    cells,
    periodic=f["periodic"] is True,
  )
}

///|
/// RC3 deprecates the depth label without a replacement. Keep the tighter
/// input limit here instead of accepting the parser default of 128.
#warnings("-deprecated")
fn parse_bounded(text : String) -> Json raise {
  @json.parse(text, reject_duplicate_keys=true, max_nesting_depth=6)
}
