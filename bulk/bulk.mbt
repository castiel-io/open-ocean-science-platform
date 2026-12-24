///|
/// Each independent module instance has a fixed 224 KiB numeric workspace.
/// Four raw inputs per row are replaced in place by seven derived fields.
const MAX_ROWS : Int32 = 4096

///|
const COLUMNS : Int32 = 7

///|
priv struct Workspace {
  buffer : FixedArray[Double]
  mut rows : Int32
  mut received : Int32
  mut ready : Bool
}

///|
let batch : Workspace = {
  buffer: FixedArray::make(MAX_ROWS * COLUMNS, 0.0),
  rows: 0,
  received: 0,
  ready: false,
}

///|
/// Clear all occupied rows, including a partially evaluated batch.
#export_name("closeBatch")
pub fn close_batch() -> Unit {
  for i in 0..<(batch.received * COLUMNS) {
    batch.buffer[i] = 0.0
  }
  batch.rows = 0
  batch.received = 0
  batch.ready = false
}

///|
/// Discard any prior batch and open exactly 1..4096 ordered rows.
/// Returns the accepted size, or zero on failure.
#export_name("openBatch")
pub fn open_batch(count : Int32) -> Int32 {
  close_batch()
  guard count >= 1 && count <= MAX_ROWS else { return 0 }
  batch.rows = count
  count
}

///|
/// Submit Absolute Salinity (g/kg), in-situ ITS-90 temperature (°C),
/// pressure (dbar) and latitude (degrees). Returns the received row count
/// or zero for an invalid sequence. Numeric validity is checked on commit.
#export_name("appendSample")
pub fn append_sample(
  sa : Double,
  t : Double,
  p : Double,
  lat : Double,
) -> Int32 {
  guard !batch.ready && batch.received < batch.rows else {
    close_batch()
    return 0
  }
  let i = batch.received * COLUMNS
  batch.buffer[i] = sa
  batch.buffer[i + 1] = t
  batch.buffer[i + 2] = p
  batch.buffer[i + 3] = lat
  batch.received += 1
  batch.received
}

///|
/// Return the number of complete output rows. Zero means invalid state.
/// Negative values identify the first invalid observation (one-based).
/// No results become readable until every row has passed.
#export_name("solveBatch")
pub fn solve_batch() -> Int32 {
  guard !batch.ready && batch.rows > 0 && batch.received == batch.rows else {
    close_batch()
    return 0
  }
  let r = batch.buffer
  for row in 0..<batch.rows {
    let i = row * COLUMNS
    let sa = r[i]
    let p = r[i + 2]
    guard @seawater.conservative_temperature(sa, r[i + 1], p) is Some(ct) &&
      @seawater.state(sa, ct, p) is Some(water) &&
      @seawater.depth_m(p, r[i + 3]) is Some(depth) else {
      close_batch()
      return -1 - row
    }
    r[i] = ct
    r[i + 1] = water.rho_kg_m3
    r[i + 2] = water.sigma0_kg_m3
    r[i + 3] = water.speed_m_s
    r[i + 4] = water.alpha
    r[i + 5] = water.beta
    r[i + 6] = depth
  }
  batch.ready = true
  batch.rows
}

///|
/// Linear index into complete rows (CT, rho, sigma0, speed, alpha, beta,
/// depth). Invalid indices and noncommitted results always return NaN.
#export_name("fieldValue")
pub fn field_value(index : Int32) -> Double {
  guard batch.ready && index >= 0 && index < batch.rows * COLUMNS else {
    return 0.0 / 0.0
  }
  batch.buffer[index]
}
