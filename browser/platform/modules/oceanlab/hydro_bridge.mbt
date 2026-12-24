///|
/// Runs only in the local build copy. The hydro package keeps the dynamic
/// height integral and three-endmember inversion private in its public API.
pub fn lab_section(
  distance_km : Double,
  delta : Double,
  latitude : Double,
  reference : Double,
  pressure : Array[Double],
  salt : Array[Double],
  temp : Array[Double],
) -> Array[Array[Double]] {
  let a : Array[Knot] = []
  let b : Array[Knot] = []
  for i in 0..<salt.length() {
    let p = pressure[i]
    let depth = @seawater.depth_m(p, latitude).unwrap()
    let standard = 1.0 / @seawater.state(35.16504, 0, p).unwrap().rho_kg_m3
    let ta = temp[i]
    let tb = ta + delta * @math.exp(-p / 350)
    let u = 1.0 / @seawater.state(salt[i], ta, p).unwrap().rho_kg_m3
    let v = 1.0 / @seawater.state(salt[i], tb, p).unwrap().rho_kg_m3
    a.push({ level: i, p, depth, anomaly: u - standard })
    b.push({ level: i, p, depth, anomaly: v - standard })
  }
  let f = 2.0 * 7.292115e-5 * @math.sin(latitude * @math.PI / 180)
  let rows : Array[Array[Double]] = []
  for i in 0..<51 {
    let p = 10.0 + 20 * i.to_double()
    let x = height(a, p, reference).unwrap()
    let y = height(b, p, reference).unwrap()
    rows.push([p, (y - x) / (f * distance_km * 1000), x, y])
  }
  rows
}

///|
pub fn lab_mixing(
  warm : Double,
  fresh : Double,
  temp : Double,
) -> Array[Array[Double]] raise {
  let tri = endmembers("36,\{temp},30,12,34.6,2")
  Array::makei(61, i => {
    let z = i.to_double() * 10
    let a = warm / 100 * @math.exp(-z / 210)
    let b = (1.0 - a) * fresh / 100 * @math.exp(-z / 85)
    let c = 1.0 - a - b
    let sa = 36.0 * a + 30 * b + 34.6 * c
    let ct = temp * a + 12 * b + 2 * c
    let f = tri.fractions(sa, ct).unwrap()
    [z, f[0] * 100, f[1] * 100, f[2] * 100, sa, ct]
  })
}

///|
/// Level data are the station's original index, sea pressure, absolute
/// salinity and conservative temperature. The numeric metadata follow the
/// order in prepareCast(). Only these inputs participate in the solves.
/// Empty CTD error fields are deliberately unused. No round trip through
/// Practical Salinity, sigma0 gradients or in-situ temperature is needed.
fn lab_observations(
  id : String, meta : Array[Double], rows : Array[Array[Double]],
) -> (@argo.Profile, @changes.Cast, Array[@seawater.Parcel]) raise {
  let levels : Array[@argo.Level] = []
  let parcels : Array[@seawater.Parcel] = []
  for r in rows {
    let level = r[0].to_int()
    levels.push({
      index: level, p_dbar: r[1], t90_c: r[4], sp: r[5],
      p_error: 0, t_error: 0, sp_error: 0,
    })
    parcels.push({ level, p_dbar: r[1], sa_g_kg: r[2], ct_c: r[3] })
  }
  let p : @argo.Profile = {
    wmo: id, cycle: meta[0].to_int(), lat: meta[1], lon: meta[2],
    index: 0, scheme: "Primary sampling", mode: "D",
    direction: if meta[6] == 1 { "A" } else if meta[6] == -1 { "D" } else { "" },
    juld: meta[3], position_qc: meta[4].to_int(), time_qc: meta[5].to_int(),
    status: "included", slots: rows.length(), levels, rejected: [],
  }
  guard @seawater.Section::new(parcels, p.lat) is Some(section) else {
    raise @pipeline.Invalid("invalid_profile")
  }
  let c : @changes.Cast = {
    wmo: p.wmo, cycle: p.cycle, profile: p.index, direction: p.direction,
    primary: true, time_qc: p.time_qc, lon: p.lon, lat: p.lat, section,
  }
  (p, c, parcels)
}

///|
/// Pass the chosen slab directly through hydro's wave_column / wave_row.
/// Keep the full diagnostic intervals so the caller can identify a bad
/// layer or suggest a different, observed slab without changing inputs.
pub fn lab_observed_modes(
  id : String, meta : Array[Double], rows : Array[Array[Double]],
  top_m : Double, bottom_m : Double, count : Int, wavelength : Double,
) -> String {
  let (p, c, parcels) = lab_observations(id, meta, rows) catch {
    _ => return "null"
  }
  let w : WaveRequest = { top_m, bottom_m, count }
  let result = wave_row(p, Some(c), w, lengths=[wavelength])
  let detail : Array[Json] = []
  let samples = c.section.readings().to_array()
  for i in 1..<samples.length() {
    let a = samples[i - 1]
    let b = samples[i]
    let n2 = if b.depth_m - a.depth_m <= 100 &&
      @seawater.buoyancy(parcels[i - 1], parcels[i], p.lat) is Some(v) {
      Some(v.n2)
    } else {
      None
    }
    detail.push(Json::array([Json(a.depth_m), Json(b.depth_m), number(n2)]))
  }
  Json::array([result, Json::array(detail)]).stringify()
}

///|
/// The same station, geometry, continuous coverage, and reference rules
/// are applied as for two local hydro --flow files.
pub fn lab_observed_flow(
  first_id : String, first_meta : Array[Double], first : Array[Array[Double]],
  second_id : String, second_meta : Array[Double], second : Array[Array[Double]],
  targets : Array[Double], reference : Double,
) -> String {
  let (a, u, _) = lab_observations(first_id, first_meta, first) catch {
    _ => return "null"
  }
  let (b, v, _) = lab_observations(second_id, second_meta, second) catch {
    _ => return "null"
  }
  let source = station(a, u) catch { _ => return "null" }
  let endpoint = station(b, v) catch { _ => return "null" }
  let _ = geometry(a, b) catch { _ => return "false" }
  let values = flow_rows(source, endpoint, reference, targets) catch {
    _ => return "[]"
  }
  Json::array(values).stringify()
}

///|
/// Reuse hydro package entry points with the already converted casts.
/// The first two rows of any depth-based result retain the actual source
/// indices, lookup method and QC at each station, including missing cells.
pub fn lab_section_analysis(
  first_id : String, first_meta : Array[Double], first : Array[Array[Double]],
  second_id : String, second_meta : Array[Double], second : Array[Array[Double]],
  action : String, args : String, extra : String, grid : String,
) -> String raise {
  let (a, u, _) = lab_observations(first_id, first_meta, first)
  let (b, v, _) = lab_observations(second_id, second_meta, second)
  let samples = [a, b]
  let casts = [Some(u), Some(v)]
  if action == "transport" {
    let (reference, edges) = transport_grid(args)
    return Json::array(transport_rows(samples, casts, 2, reference, edges)).stringify()
  }
  if action == "budget" {
    return Json::array(budgets([u, v], parse_window(args))).stringify()
  }
  let depths = section_depths(grid)
  let sites = transect(samples, casts, depths, 2)
  let out = [section_row(sites[0], 0, depths), section_row(sites[1], 1, depths)]
  match action {
    "front" => out.append(front_rows(sites, depths, criterion(args)))
    "between" => out.append(between_rows(sites, depths, blend_settings(args, extra, 2)))
    "objective" => out.append(objective_rows(sites, depths, grid_plan(args, extra, depths.length())))
    _ => raise @pipeline.Invalid("invalid_method")
  }
  Json::array(out).stringify()
}

///|
pub fn lab_water_mass(
  id : String, meta : Array[Double], rows : Array[Array[Double]], vertices : String,
) -> String raise {
  let (p, cast, _) = lab_observations(id, meta, rows)
  mixing_row(p, Some(cast), endmembers(vertices)).stringify()
}

///|
/// Preserve measured order. Partial legs and QC flags belong to the original
/// hydro transect and must not be replaced by a sum of valid adjacent pairs.
pub fn lab_multistation(
  ids : Array[String], metas : Array[Array[Double]],
  samples : Array[Array[Array[Double]]], grid : String,
) -> String raise {
  let profiles : Array[@argo.Profile] = []
  let casts : Array[@changes.Cast?] = []
  for i, id in ids {
    let (profile, cast, _) = lab_observations(id, metas[i], samples[i])
    profiles.push(profile)
    casts.push(Some(cast))
  }
  let (reference, edges) = transport_grid(grid)
  Json::array(transport_rows(profiles, casts, ids.length(), reference, edges)).stringify()
}
