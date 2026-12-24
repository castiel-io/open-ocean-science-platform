///|
/// Water level relative to one datum, in metres. Count elapsed hours from
/// the same UTC epoch for training, predictions and held-out observations.
pub(all) struct Sample {
  hours : Double
  level_m : Double
}

///|
/// Fixed harmonics and a constant offset. Not for navigation.
pub struct Model {
  priv frequencies : Array[Double]
  priv beta : Array[Double]
  priv last_hour : Double
}

///|
/// Positive bias means that predictions exceed observations on average.
pub(all) struct Errors {
  count : Int32
  bias_m : Double
  mae_m : Double
  rmse_m : Double
  max_abs_m : Double
}

///|
/// Angular speeds of M2, S2, N2, K1, O1, Q1 and M4, in radians per hour.
/// Source: https://tidesandcurrents.noaa.gov/harcon.html
let omega : Array[Double] = [
  28.984104, 30.0, 28.43973, 15.041069, 13.943035, 13.398661, 57.96821,
].map(fn(d) { d * 3.141592653589793 / 180.0 })

///|
/// Add MN4, MS4, S4, MK3 and M6. Degrees per hour follow NOAA CO-OPS.
/// https://api.tidesandcurrents.noaa.gov/mdapi/prod/webapi/stations/8443970/harcon.json
let expanded : Array[Double] = omega +
  [57.423832, 58.984104, 60.0, 44.025173, 86.95232].map(fn(d) {
    d * 3.141592653589793 / 180.0
  })

///|
fn valid(p : Sample) -> Bool {
  p.hours >= 0.0 && p.hours < 1000000.0 && p.level_m.abs() < 100.0
}

///|
fn solve_upper(r : Array[Array[Double]], rhs : Array[Double]) -> Array[Double] {
  let n = r.length()
  let x = Array::make(n, 0.0)
  for reverse in 0..<n {
    let j = n - 1 - reverse
    let mut value = rhs[j]
    for i in (j + 1)..<n {
      value -= r[j][i] * x[i]
    }
    x[j] = value / r[j][j]
  }
  x
}

// Reject nearly aliased sampling schedules using ||R||_1 ||R^-1||_1.
// A separate diagonal check protects the solves themselves.

///|
fn conditioned(r : Array[Array[Double]]) -> Bool {
  let n = r.length()
  for i in 0..<n {
    if !(r[i][i].abs() > 1.0e-10 * r[0][0]) {
      return false
    }
  }
  let mut norm = 0.0
  let mut inv_norm = 0.0
  for j in 0..<n {
    let e = Array::make(n, 0.0)
    e[j] = 1.0
    let v = solve_upper(r, e)
    let mut col = 0.0
    let mut inv = 0.0
    for i in 0..<n {
      col += r[i][j].abs()
      inv += v[i].abs()
    }
    if col > norm {
      norm = col
    }
    if inv > inv_norm {
      inv_norm = inv
    }
  }
  norm * inv_norm < 1.0e6
}

///|
/// Fit M2, S2, N2, K1, O1, Q1 and M4 by streaming QR. Use increasing
/// hours in [0, 1e6) and |level| < 100 m. Omit missing readings without
/// compressing their time gaps. At least 15 samples spanning 28 days are
/// required. A valid fit is not evidence of predictive skill.
pub fn fit(samples : Array[Sample]) -> Model? {
  solve(samples, omega)
}

///|
/// Fit the original seven terms plus MN4, MS4, S4, MK3 and M6.
/// Uses the same gaps, time origin and conditioning checks as fit.
pub fn fit_extended(samples : Array[Sample]) -> Model? {
  solve(samples, expanded)
}

///|
/// Height amplitudes in metres for the fitted basis, excluding its mean.
pub fn Model::amplitudes(self : Model) -> Array[(String, Double)] {
  let names = [
    "M2", "S2", "N2", "K1", "O1", "Q1", "M4", "MN4", "MS4", "S4", "MK3", "M6",
  ]
  Array::makei(self.frequencies.length(), fn(i) {
    let x = self.beta[2 * i + 1]
    let y = self.beta[2 * i + 2]
    (names[i], (x * x + y * y).sqrt())
  })
}

///|
fn solve(samples : Array[Sample], frequencies : Array[Double]) -> Model? {
  let n = 1 + frequencies.length() * 2
  guard samples.length() >= n &&
    samples[samples.length() - 1].hours - samples[0].hours >= 672.0 else {
    return None
  }
  let r = Array::makei(n, fn(_) { Array::make(n + 1, 0.0) })
  let mut last_hour = -1.0
  for p in samples {
    guard valid(p) && p.hours > last_hour else { return None }
    last_hour = p.hours
    let row = [1.0]
    for w in frequencies {
      row.push(@math.cos(w * p.hours))
      row.push(@math.sin(w * p.hours))
    }
    row.push(p.level_m)
    for j in 0..<n {
      let b = row[j]
      if b == 0.0 {
        continue
      }
      let a = r[j][j]
      let scale = (a * a + b * b).sqrt()
      guard scale > 0.0 else { return None }
      let cs = a / scale
      let sn = b / scale
      for i in j..<(n + 1) {
        let old = r[j][i]
        r[j][i] = cs * old + sn * row[i]
        row[i] = cs * row[i] - sn * old
      }
    }
  }
  guard conditioned(r) else { return None }
  let beta = solve_upper(r, r.map(fn(row) { row[n] }))
  for x in beta {
    guard x.abs() < 100.0 else { return None }
  }
  Some({ frequencies, beta, last_hour, })
}

///|
/// Evaluate a fitted model in metres at an elapsed hour in [0, 1e6).
/// Reject predictions outside the same level envelope as input observations.
pub fn predict(model : Model, hours : Double) -> Double? {
  guard hours >= 0.0 && hours < 1000000.0 else { return None }
  let mut y = model.beta[0]
  for i, w in model.frequencies {
    let angle = w * hours
    y += model.beta[2 * i + 1] * @math.cos(angle) +
      model.beta[2 * i + 2] * @math.sin(angle)
  }
  if y.abs() < 100.0 {
    Some(y)
  } else {
    None
  }
}

///|
/// Evaluate a nonempty chronological holdout strictly after the last input.
/// Samples receive equal weight, even when gaps are irregular.
pub fn evaluate(model : Model, holdout : Array[Sample]) -> Errors? {
  guard !holdout.is_empty() else { return None }
  let mut last = model.last_hour
  let mut bias = 0.0
  let mut absolute = 0.0
  let mut squares = 0.0
  let mut peak = 0.0
  for p in holdout {
    guard valid(p) && p.hours > last else { return None }
    guard predict(model, p.hours) is Some(y) else { return None }
    let e = y - p.level_m
    bias += e
    absolute += e.abs()
    squares += e * e
    if e.abs() > peak {
      peak = e.abs()
    }
    last = p.hours
  }
  let count = holdout.length()
  let n = count.to_double()
  Some({
    count,
    bias_m: bias / n,
    mae_m: absolute / n,
    rmse_m: (squares / n).sqrt(),
    max_abs_m: peak,
  })
}
