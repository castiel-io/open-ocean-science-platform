///|
/// Constant diffuse attenuation at a single wavelength within each layer.
pub(all) struct Layer {
  bottom_m : Double
  kd_m_inv : Double
}

///|
pub(all) struct Light {
  transmittance : Double
  optical_depth : Double
  one_percent_m : Double?
}

///|
/// Transmittance at the requested depth and the first 1% crossing within
/// the entire supplied column. Never extend a measurement below its layer.
pub fn light(layers : Array[Layer], depth_m : Double) -> Light? {
  guard layers.length() >= 1 &&
    layers.length() <= 4096 &&
    depth_m >= 0 &&
    depth_m <= 12000 else {
    return None
  }
  let limit = @math.ln(100.0)
  let mut top = 0.0
  let mut whole = 0.0
  let mut tau = 0.0
  let mut crossing = None
  for layer in layers {
    let b = layer.bottom_m
    let k = layer.kd_m_inv
    guard b > top && b <= 12000 && k >= 0 && k <= 100 else { return None }
    if depth_m > top {
      tau += k * ((if b < depth_m { b } else { depth_m }) - top)
    }
    let next = whole + k * (b - top)
    if crossing is None && k > 0 && next >= limit {
      crossing = Some(top + (limit - whole) / k)
    }
    top = b
    whole = next
  }
  guard depth_m <= top else { return None }
  Some({
    transmittance: @math.exp(-tau),
    optical_depth: tau,
    one_percent_m: crossing,
  })
}

///|
pub(all) struct Screen {
  reference_count : Int32
  median_mg_m3 : Double?
  fold_change : Double?
  elevated : Bool?
}

///|
/// Monthly observations starting in January. Build a separate fixed median
/// per calendar month. A high value alone cannot identify a harmful bloom.
pub fn screen(
  chlorophyll : Array[Double?],
  years : Int32,
  factor : Double,
) -> Array[Screen]? {
  guard years >= 3 &&
    years <= 100 &&
    chlorophyll.length() <= 2400 &&
    chlorophyll.length() > years * 12 &&
    factor > 1 &&
    factor <= 100 else {
    return None
  }
  let groups : Array[Array[Double]] = Array::makei(12, _ => [])
  for i, v in chlorophyll {
    if v is Some(c) {
      guard c >= 0 && c <= 1000 && (c == 0 || c >= 1.0e-9) else { return None }
      if i < years * 12 {
        groups[i % 12].push(c)
      }
    }
  }
  let centers : Array[Double?] = []
  for m in groups {
    m.sort()
    let n = m.length()
    centers.push(
      if n >= 3 && n * 5 >= years * 4 {
        Some((m[(n - 1) / 2] + m[n / 2]) / 2)
      } else {
        None
      },
    )
  }
  let results = []
  for i, c in chlorophyll {
    let center = centers[i % 12]
    let ratio = if i >= years * 12 &&
      center is Some(mid) &&
      mid > 0 &&
      c is Some(v) {
      Some(v / mid)
    } else {
      None
    }
    results.push({
      reference_count: groups[i % 12].length(),
      median_mg_m3: center,
      fold_change: ratio,
      elevated: ratio.map(x => x >= factor),
    })
  }
  Some(results)
}
