///|
/// Contiguous water layer, positive downward in metres. N² in s⁻².
pub(all) struct Layer {
  top_m : Double
  bottom_m : Double
  n2 : Double
}

///|
/// Hydrostatic long-wave eigenspeed and relative vertical displacement
/// sampled at 65 equally spaced depths. Arbitrary amplitude, positive
/// derivative at the top, normalized by the largest absolute sampled value.
pub struct Mode {
  order : Int32
  speed_m_s : Double
  displacement : Array[Double]
}

///|
pub struct Solution {
  coriolis_s_inv : Double
  min_n_rad_s : Double
  max_n_rad_s : Double
  modes : Array[Mode]
}

///|
/// Piecewise-constant stratification, rigid lids. In one layer, displacement
/// and the scaled derivative (c/N) dW/dz are A sin(theta), A cos(theta).
/// Continuity rescales the second coordinate by N_old/N_new. Apply only
/// the change in angle so the unwrapped phase retains the node count.
fn jump(theta : Double, ratio : Double) -> Double {
  let s = @math.sin(theta)
  let c = @math.cos(theta)
  @math.atan2((1.0 - ratio) * s * c, s * s + ratio * c * c)
}

///|
fn bottom_phase(layers : Array[Layer], slowness : Double) -> Double {
  let mut phase = 0.0
  let mut prev = 0.0
  for i, l in layers {
    let n = l.n2.sqrt()
    if i > 0 && n != prev {
      phase += jump(phase, prev / n)
    }
    phase += (l.bottom_m - l.top_m) * n * slowness
    prev = n
  }
  phase
}

///|
fn shape(layers : Array[Layer], slowness : Double) -> Array[Double]? {
  let first = layers[0].top_m
  let step = (layers[layers.length() - 1].bottom_m - first) / 64
  let mut phase = 0.0
  let mut scale = 1.0
  let mut prev = 0.0
  let mut largest = 0.0
  let values = [0.0]
  for i, l in layers {
    let n = l.n2.sqrt()
    if i > 0 && n != prev {
      let ratio = prev / n
      scale *= @math.hypot(@math.sin(phase), ratio * @math.cos(phase))
      phase += jump(phase, ratio)
    }
    while values.length() < 64 {
      let z = first + step * values.length().to_double()
      if z > l.bottom_m {
        break
      }
      let value = scale * @math.sin(phase + (z - l.top_m) * n * slowness)
      guard !value.is_nan() && !value.is_inf() else { return None }
      largest = largest.max(value.abs())
      values.push(value)
    }
    phase += (l.bottom_m - l.top_m) * n * slowness
    prev = n
  }
  guard largest > 0 && values.length() == 64 else { return None }
  values.push(0)
  Some(values.map(x => x / largest))
}

///|
/// Solve W'' + N² W/c² = 0, W(top) = W(bottom) = 0, without a barotropic
/// mode. Linear, hydrostatic, Boussinesq, no mean current or dissipation.
/// Frequency bounds are separate local diagnostics. See
/// https://doi.org/10.1175/JPO-D-14-0002.1
pub fn solve(
  layers : Array[Layer],
  latitude : Double,
  count : Int32,
) -> Solution? {
  guard !layers.is_empty() &&
    layers.length() <= 10000 &&
    count >= 1 &&
    count <= 8 &&
    latitude.abs() <= 90 else {
    return None
  }
  let mut total = 0.0
  let mut lo_n = 1.0
  let mut hi_n = 0.0
  for i, l in layers {
    guard l.top_m >= 0 &&
      l.bottom_m <= 12000 &&
      l.bottom_m - l.top_m >= 1.0e-6 &&
      (i == 0 || layers[i - 1].bottom_m == l.top_m) &&
      l.n2 >= 1.0e-14 &&
      l.n2 <= 1 else {
      return None
    }
    let n = l.n2.sqrt()
    total += n * (l.bottom_m - l.top_m)
    lo_n = lo_n.min(n)
    hi_n = hi_n.max(n)
  }
  let modes : Array[Mode] = []
  for order in 1..<(count + 1) {
    let target = order.to_double() * @math.PI
    let mut lo = 0.0
    let mut hi = target / total
    // The terminal phase increases with slowness. Its crossings of n*pi
    // identify consecutive modes without assuming a uniform N profile.
    for _ in 0..<32 {
      if bottom_phase(layers, hi) >= target {
        break
      }
      hi *= 2
    }
    guard bottom_phase(layers, hi) >= target else { return None }
    for _ in 0..<60 {
      let mid = (hi + lo) * 0.5
      if bottom_phase(layers, mid) < target {
        lo = mid
      } else {
        hi = mid
      }
    }
    let root = (hi + lo) * 0.5
    guard (bottom_phase(layers, root) - target).abs() < 1.0e-7 &&
      shape(layers, root) is Some(displacement) else {
      return None
    }
    modes.push({ order, speed_m_s: 1 / root, displacement, })
  }
  Some({
    coriolis_s_inv: 2.0 * 7.292115e-5 * @math.sin(latitude * @math.PI / 180),
    min_n_rad_s: lo_n,
    max_n_rad_s: hi_n,
    modes,
  })
}
