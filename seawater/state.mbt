///|
/// Derived from the TEOS-10 specific volume equation K.3 (Roquet et al., 2015).
/// https://www.teos-10.org/pubs/gsw/pdf/specvol.pdf#page=4
/// Coefficients for litres/kg in descending powers of pressure, CT and
/// transformed salinity. Ragged rows omit leading zero powers.
let volume_litres : Array[Array[Array[Double]]] = [
  [[1.9613503930e-6]],
  [[-1.2647261286e-5]],
  [[3.1454099902e-4], [-1.1147125423e-4, 1.0531153080e-4]],
  [
    [2.8695905159e-4],
    [-2.7295696237e-4, -3.6527006553e-4],
    [1.6746303780e-5, 3.6310188515e-4, -1.1309361437e-3],
  ],
  [
    [-6.3352916514e-5],
    [7.7618888092e-6, -4.6132540037e-4],
    [-6.5731104067e-4, 3.9137387080e-4, 2.1305028740e-3],
    [-1.3544185627e-3, 5.4620748834e-3, -5.5699154557e-3, -1.1736386731e-3],
    [
      -1.7811974727e-3, 4.9263106998e-3, -4.8122251597e-3, -5.8484432984e-4, 9.9856169219e-3,
    ],
  ],
  [
    [5.0736766814e-4],
    [1.2956717783e-3, -3.4102187482e-3],
    [3.1655306078e-4, -3.4558773655e-3, 7.9279656173e-3],
    [-4.8826139200e-4, 2.9283346295e-3, -2.3678308361e-4, -1.1716606853e-2],
    [
      2.5909225260e-3, -9.8447117844e-3, 1.1100834765e-2, -9.5677088156e-3, 1.8505765429e-2,
    ],
    [
      3.0927427253e-3, -1.7322218612e-2, 3.7470777305e-2, -3.4792460974e-2, 2.4262468747e-2,
      -6.0799143809e-2,
    ],
  ],
  [
    [2.0543094268e-4],
    [-3.3052758900e-4, -8.0539615540e-4],
    [4.3703680598e-3, -8.7595873154e-3, 6.9111322702e-3],
    [2.2863324556e-3, -1.4353633048e-2, 2.4141479483e-2, -1.6521159259e-2],
    [
      3.8595339244e-3, -1.8698584187e-2, 3.5907822760e-2, -3.7435842344e-2, 2.7762106484e-2,
    ],
    [
      1.3864594581e-3, -1.1959409788e-2, 3.4532461828e-2, -4.3592678561e-2, 3.5009599764e-2,
      -1.5649734675e-2,
    ],
    [
      3.1932457305e-2, -2.1092370507e-1, 5.8086069943e-1, -8.5047933937e-1, 6.6928067038e-1,
      -3.1038981976e-1, 1.0769995862e+0,
    ],
  ],
]

///|
/// In-situ density, sound speed, potential density anomaly referenced to
/// 0 dbar, thermal expansion (1/K) and saline contraction (kg/g).
pub(all) struct State {
  rho_kg_m3 : Double
  speed_m_s : Double
  sigma0_kg_m3 : Double
  alpha : Double
  beta : Double
}

///|
/// Evaluate the 75-term fit and its three partial derivatives together.
/// SA is Absolute Salinity in g/kg, CT is Conservative Temperature in °C.
/// Input guards reject invalid values. They do not test the full
/// oceanographic funnel of the approximation.
pub fn state(sa : Double, ct : Double, p_dbar : Double) -> State? {
  guard sa >= 0 &&
    sa <= 42 &&
    ct >= -4 &&
    ct <= 42 &&
    p_dbar >= 0 &&
    p_dbar <= 10000 else {
    return None
  }
  let scale = 35.0 / (40.0 * 35.16504)
  let x = ((sa + 24.0) * scale).sqrt()
  let y = ct / 40.0
  let z = p_dbar / 10000.0
  let mut v = 0.0
  let mut vx = 0.0
  let mut vy = 0.0
  let mut vz = 0.0
  let mut surface = 0.0
  for plane in volume_litres {
    let mut h = 0.0
    let mut hx = 0.0
    let mut hy = 0.0
    for row in plane {
      let mut g = 0.0
      let mut gx = 0.0
      for coefficient in row {
        gx = gx * x + g
        g = g * x + coefficient
      }
      hy = hy * y + h
      hx = hx * y + gx
      h = h * y + g
    }
    surface = h
    vz = vz * z + v
    vx = vx * z + hx
    vy = vy * z + hy
    v = v * z + h
  }
  guard surface > 0 && v > 0 && vz < 0 else { return None }
  // c = v_SI / sqrt(-dv_SI/dP), with 1e8 Pa per unit of z.
  Some({
    rho_kg_m3: 1000.0 / v,
    speed_m_s: v / (-vz * 1.0e-5).sqrt(),
    sigma0_kg_m3: 1000.0 / surface - 1000.0,
    alpha: vy / (40.0 * v),
    beta: -vx * scale / (2.0 * x * v),
  })
}
