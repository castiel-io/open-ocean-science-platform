///|
fn depths(arg : Array[String]?) -> Array[Double] raise {
  match arg {
    None | Some([]) =>
      [10, 25, 50, 100, 200, 300, 500, 700, 1000, 1200, 1500, 1800, 2000]
    Some([text]) => {
      let zs : Array[Double] = []
      guard !text.is_empty() else { raise Invalid("Empty depth list.") }
      for item in text.split(",") {
        let z = @string.parse_double(item) catch {
          _ => raise Invalid("Expected depths in metres separated by commas.")
        }
        guard zs.length() < 64 && z >= 0 && !z.is_inf() && !zs.contains(z) else {
          raise Invalid(
            "Expected up to 64 distinct, finite, nonnegative depths.",
          )
        }
        zs.push(z)
      }
      zs
    }
    _ => raise Invalid("Expected a single depth list.")
  }
}

///|
fn comparisons(
  casts : Array[@changes.Cast?],
  grid : Array[Double],
) -> Array[@changes.Comparison] raise {
  let primary = []
  for item in casts {
    if item is Some(cast) && cast.primary {
      primary.push(cast)
    }
  }
  guard primary.length() <= 64 else {
    raise Invalid("At most 64 primary profiles per comparison batch.")
  }
  guard @changes.pairs(primary, grid) is Some(pairs) else {
    raise Invalid(
      "Check for multiple primary profiles in a single cycle and direction.",
    )
  }
  pairs
}

///|
fn lookup_method(lookup : @seawater.Lookup) -> String {
  match lookup {
    Sample(_, _) => "sample"
    Linear(_, _, _) => "linear"
    Outside => "outside"
    Gap => "gap"
  }
}

///|
fn pair_row(pair : @changes.Comparison) -> Json {
  let a = pair.earlier
  let b = pair.later
  {
    "kind": "pair",
    "wmo": Json(a.wmo),
    "direction": Json(a.direction),
    "first": Json(a.cycle),
    "last": Json(b.cycle),
    "first_qc": Json(a.time_qc),
    "last_qc": Json(b.time_qc),
    "separation_km": Json(pair.separation_km),
    "mld_delta_m": number(pair.mld_delta_m),
    "heat_delta_j_m2": number(pair.heat_delta_j_m2),
  }
}

///|
fn difference(
  pair : @changes.Comparison,
  change : @changes.DepthChange,
) -> Json {
  let delta = change.delta
  {
    "kind": "delta",
    "wmo": Json(pair.earlier.wmo),
    "direction": Json(pair.earlier.direction),
    "first": Json(pair.earlier.cycle),
    "last": Json(pair.later.cycle),
    "depth_m": Json(change.depth_m),
    "method_a": Json(lookup_method(change.earlier)),
    "method_b": Json(lookup_method(change.later)),
    "sa_g_kg": number(delta.map(x => x.sa_g_kg)),
    "ct_c": number(delta.map(x => x.ct_c)),
    "rho_kg_m3": number(delta.map(x => x.rho_kg_m3)),
    "speed_m_s": number(delta.map(x => x.speed_m_s)),
    "sigma0_kg_m3": number(delta.map(x => x.sigma0_kg_m3)),
  }
}
