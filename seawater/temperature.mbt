///|
/// TEOS-10 Manual, Appendices G and H, and the definition of potential enthalpy.
/// https://www.teos-10.org/pubs/TEOS-10_Manual.pdf#page=165
/// https://www.teos-10.org/pubs/gsw/pdf/CT_from_pt.pdf
///
/// Write Gibbs energy in x = sqrt(SA/35.16504), t in °C and r = p/1000 dbar.
/// A term g_ijk becomes B_ijk = g_ijk (35/40)^(i/2) / (40^j 10^k).
/// With cp0 = 3991.86795711963 J/(kg K), use scaled entropy E = -273.15 (g_t - g_t(x,0,0))/cp0.
/// The coefficient for x^i t^(j-1) r^k is -273.15 j B_ijk / cp0.
/// The salinity logarithm cancels at fixed SA, including the fresh-water limit.
/// Rows descend in t from degree six to one, then in x.
let surface_entropy : Array[Array[Double]] = [
  [-8.919062759054222e-12],
  [-1.8682655154130208e-10, 0.0, 1.9028864110562705e-09],
  [
    -6.3874061555129925e-09, 0.0, 6.332396332001687e-08, 0.0, -1.9387288127083465e-07,
  ],
  [
    1.403026418860064e-06, -7.662371851503977e-08, -8.553090130971077e-06, 0.0, 1.5843533721107627e-05,
  ],
  [
    -0.00012123196169652074, 2.6312658911963676e-05, 0.0006322272321243581, 0.0,
    -0.002363095525653594,
  ],
  [
    0.004489567971441052, 0.0030149935097890704, -0.06586296059315791, 0.0, 1.057001779577038,
  ],
]

///|
/// Pressure contribution to E, descending in r from degree five to one.
/// Each plane descends in t to degree zero. Rows descend in x.
let compression_entropy : Array[Array[Array[Double]]] = [
  [
    [5.334296172822528e-11],
    [5.927466847182755e-09, 0.0, -3.715741847201656e-09],
    [-1.0547559433268211e-07, 0.0, 3.6486794489984335e-08],
  ],
  [
    [-2.1656978207886457e-12],
    [2.8199074818723416e-10],
    [3.1232169970465903e-09, 0.0, -1.565298903676904e-08],
    [-3.3083010736684184e-07, 0.0, 4.752262965042414e-07],
    [4.738516169356421e-06, 0.0, -4.957448618514116e-06],
  ],
  [
    [-8.189748736048149e-13],
    [1.846726848912471e-10],
    [3.4134594471926224e-09, 0.0, -1.62723157529519e-08],
    [-3.187177481359113e-07, 0.0, 7.683410346411981e-07],
    [
      -1.7949922956758589e-06, 1.3345347922765903e-05, 0.0, -2.3391608441869926e-05,
    ],
    [
      4.1280955982911496e-05, -0.00018663651337449947, 0.0, 0.0003361672019829075,
    ],
  ],
  [
    [2.2341955435243266e-11],
    [-4.026767624649617e-09],
    [-6.99078060164903e-08, 0.0, 3.2269068681645245e-07],
    [5.750351266770513e-06, 0.0, -1.6016971747796146e-05],
    [3.793849647922037e-05, -0.0002525227143351317, 0.0, 0.0006471090893184675],
    [-0.0011648251564930307, 0.005148457465372579, 0.0, -0.013277390515510296],
  ],
  [
    [2.815646847166276e-12],
    [-6.36601976676598e-10],
    [6.502476384616516e-08],
    [
      -2.0526774011143566e-06, 2.7853121843567546e-06, 0.0, -4.25494256505573e-06,
    ],
    [0.00012084764123521643, -0.0001948439905558496, 0.0, 0.0002157066992265435],
    [-0.002681709569625124, 0.00644209836695457, 0.0, -0.012445401867377344],
    [
      0.0029689383115212398, 0.0245436598808519, -0.10913650542610147, 0.0, 0.046356259263292246,
    ],
  ],
]

///|
/// Conservative Temperature for zero potential temperature. Its coefficients
/// are (B_i00 - 273.15 B_i10)/cp0. The two log terms cancel in this difference.
let at_zero_pt : Array[Double] = [
  -0.007627653124767823, 0.020742045596870918, 0.04430680015518659, -0.32373551846382814,
  0.1921643339226187, 0.05886542986531997, 0.0, 0.015284479562504283,
]

///|
fn temperature_row(row : Array[Double], x : Double) -> Double {
  let mut total = 0.0
  for a in row {
    total = total * x + a
  }
  total
}

///|
/// Evaluate the surface entropy difference and its derivative in t.
/// Its constant term vanishes because the reference temperature is 0 °C.
fn surface_entropy_jet(c : Array[Double], t : Double) -> (Double, Double) {
  let mut value = 0.0
  let mut slope = 0.0
  for a in c {
    slope = slope * t + value
    value = value * t + a
  }
  (value * t, slope * t + value)
}

///|
/// Find the zero-pressure state of equal entropy at fixed salinity.
/// https://www.teos-10.org/pubs/gsw/pdf/pt0_from_t.pdf
fn surface_temperatures(
  sa_g_kg : Double,
  t90_c : Double,
  p_dbar : Double,
) -> (Double, Double)? {
  guard sa_g_kg >= 0 &&
    sa_g_kg <= 42 &&
    t90_c >= -3 &&
    t90_c <= 40 &&
    p_dbar >= 0 &&
    p_dbar <= 10000 else {
    return None
  }
  let x = (sa_g_kg / 35.16504).sqrt()
  let c = surface_entropy.map(fn(row) { temperature_row(row, x) })
  let mut pt = t90_c
  if p_dbar > 0 {
    let r = p_dbar / 1000.0
    let mut shift = 0.0
    for plane in compression_entropy {
      let mut block = 0.0
      for row in plane {
        block = block * t90_c + temperature_row(row, x)
      }
      shift = shift * r + block
    }
    let (initial, _) = surface_entropy_jet(c, t90_c)
    let target = initial + r * shift
    let mut done = false
    for _ in 0..<10 {
      let (value, slope) = surface_entropy_jet(c, pt)
      guard slope > 0 else { return None }
      let change = (value - target) / slope
      pt -= change
      if change.abs() <= 2.0e-14 {
        done = true
        break
      }
    }
    guard done else { return None }
  }
  // At zero sea pressure dCT = (1 + pt/273.15) dE. Integrate
  // each A_n pt^n in E to obtain A_n pt^n (1 + n pt / ((n+1) 273.15)).
  let mut total = 0.0
  for i, a in c {
    let n = (c.length() - i).to_double()
    total = total * pt + a * (1.0 + n * pt / ((n + 1.0) * 273.15))
  }
  let ct = temperature_row(at_zero_pt, x) + pt * total
  Some((pt, ct))
}

///|
/// Potential temperature (ITS-90 °C) referenced to zero sea pressure.
/// Accept Absolute Salinity 0..42 g/kg, in-situ temperature -3..40 °C and
/// sea pressure 0..10000 dbar. No freezing or phase-equilibrium test.
pub fn potential_temperature_0(
  sa_g_kg : Double,
  t90_c : Double,
  p_dbar : Double,
) -> Double? {
  guard surface_temperatures(sa_g_kg, t90_c, p_dbar) is Some((pt, _)) else {
    return None
  }
  Some(pt)
}

///|
/// Conservative Temperature (°C), equal to zero-pressure potential enthalpy
/// divided by cp0. Inputs: Absolute Salinity 0..42 g/kg, ITS-90 in-situ
/// temperature -3..40 °C, sea pressure 0..10000 dbar. No phase check.
/// Out-of-range or non-finite inputs and failed convergence return None.
/// https://www.teos-10.org/pubs/gsw/pdf/CT_from_t.pdf
pub fn conservative_temperature(
  sa_g_kg : Double,
  t90_c : Double,
  p_dbar : Double,
) -> Double? {
  guard surface_temperatures(sa_g_kg, t90_c, p_dbar) is Some((_, ct)) else {
    return None
  }
  Some(ct)
}
