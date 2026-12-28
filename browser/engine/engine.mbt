///|
#export_name("gridHash")
pub fn grid_hash() -> String {
  @pipeline.GRID_SHA256
}

///|
#export_name("boundariesHash")
pub fn boundaries_hash() -> String {
  @pipeline.BOUNDARIES_SHA256
}

///|
/// Receive already verified atlas text from the host. All CDF decoding,
/// quality checks, conversions and cycle pairing share the CLI code.
#export_name("runBatch")
pub fn run_batch(
  files : FixedArray[Bytes],
  grid : String,
  boundaries : String,
  levels : Bool,
  compare : Bool,
  depths : String,
  path : String,
  bearing : String,
  emit : (String) -> Unit,
) -> String {
  fn load() -> @salinity.Atlas? raise {
    if grid.is_empty() && boundaries.is_empty() {
      None
    } else {
      Some(@salinity.Atlas::read(grid, boundaries))
    }
  }
  analyze_profiles(
    Array::from_fixed_array(files),
    load,
    levels,
    compare,
    depths,
    path,
    bearing,
    emit,
  )
}

///|
/// Bind one verified, parsed atlas to a caller-owned function. No global
/// atlas or input file is kept by the engine between independent sessions.
#export_name("openProfileAtlas")
pub fn open_profile_atlas(
  grid : String,
  boundaries : String,
  ready : (
    (FixedArray[Bytes], Bool, Bool, String, String, String, (String) -> Unit) -> String,
  ) -> Unit,
) -> Bool {
  open_workspace_atlas(grid, boundaries, (profile, _) => ready(profile))
}

///|
/// Bind both entry points to one immutable atlas. Each invocation still
/// decodes, screens and computes its own files before emitting any rows.
#export_name("openWorkspaceAtlas")
pub fn open_workspace_atlas(
  grid : String,
  boundaries : String,
  ready : (
    (FixedArray[Bytes], Bool, Bool, String, String, String, (String) -> Unit) -> String,
    (FixedArray[Bytes], String, String, String, Bool, Bool, (String) -> Unit) -> String,
  ) -> Unit,
) -> Bool {
  open_observation_atlas(grid, boundaries, (profile, study, _) => {
    ready(profile, study)
  })
}

///|
/// Screen S-profile oxygen with the same verified atlas used for core casts.
#export_name("openObservationAtlas")
pub fn open_observation_atlas(
  grid : String,
  boundaries : String,
  ready : (
    (FixedArray[Bytes], Bool, Bool, String, String, String, (String) -> Unit) -> String,
    (FixedArray[Bytes], String, String, String, Bool, Bool, (String) -> Unit) -> String,
    (Bytes) -> String,
  ) -> Unit,
) -> Bool {
  let atlas = @salinity.Atlas::read(grid, boundaries) catch {
    _ => return false
  }
  ready(
    (files, levels, compare, depths, path, bearing, emit) => {
      analyze_profiles(
        Array::from_fixed_array(files),
        () => Some(atlas),
        levels,
        compare,
        depths,
        path,
        bearing,
        emit,
      )
    },
    (files, depths, path, bearing, levels, diagnostics, emit) => {
      study_with_atlas(
        Array::from_fixed_array(files),
        atlas,
        depths,
        path,
        bearing,
        levels,
        diagnostics,
        emit,
      )
    },
    bytes => {
      let p = @argo.read_oxygen(bytes) catch {
        Failure(msg) => return msg
        _ => return "invalid S-profile"
      }
      let rows : Array[Array[Double]] = []
      for l in p.levels {
        let w = l.water
        guard atlas.salinity(w.sp, w.p_dbar, p.lon, p.lat) is Some(sa) else {
          return "invalid salinity"
        }
        rows.push([
          w.index.to_double(),
          w.p_dbar,
          w.t90_c,
          w.sp,
          sa,
          l.doxy_umol_kg,
          l.doxy_error_umol_kg,
          l.temp_qc.to_double(),
          l.psal_qc.to_double(),
        ])
      }
      let rejected : Array[Json] = p.rejected.map(r => {
        "index": Json(r.index),
        "reason": Json(r.reason),
      })
      let cast : Json = {
        "wmo": Json(p.wmo),
        "cycle": Json(p.cycle),
        "direction": Json(p.direction),
        "profile": 0,
        "lat": Json(p.lat),
        "lon": Json(p.lon),
        "juld": Json(p.juld),
        "time_qc": Json(p.time_qc),
        "slots": Json(p.slots),
        "unsampled": Json(p.unsampled),
        "rejected": Json(rejected),
        "samples": Json(rows),
        "chlorophyll": match p.chlorophyll {
          Some(c) => c.report()
          None => Json::null()
        },
      }
      cast.stringify()
    },
  )
  true
}

///|
fn analyze_profiles(
  files : Array[Bytes],
  load : () -> @salinity.Atlas? raise,
  levels : Bool,
  compare : Bool,
  depths : String,
  path : String,
  bearing : String,
  emit : (String) -> Unit,
) -> String {
  let science = if path.is_empty() {
    None
  } else {
    let option = @pipeline.settings(path) catch {
      @pipeline.Invalid(message) => return message
      _ => return "Invalid path."
    }
    Some(option)
  }
  let bearing_deg = if bearing.is_empty() {
    None
  } else {
    Some(@pipeline.bearing(bearing)) catch {
      _ => return "Invalid bearing."
    }
  }
  let atlas = load() catch { _ => return "Could not read the salinity atlas." }
  @pipeline.run(
    files.length(),
    i => files[i],
    atlas,
    levels~,
    compare~,
    science~,
    bearing_deg~,
    requested=if depths.is_empty() { None } else { Some([depths]) },
    emit~,
  ) catch {
    @pipeline.Invalid(message) => return message
    _ => return "Invalid batch."
  }
  ""
}

///|
#export_name("readPAR")
pub fn read_par(bytes : Bytes) -> String {
  let p = @argo.read_radiometry(bytes) catch {
    Failure(msg) => return msg
    _ => return "invalid S-profile"
  }
  p.report().stringify()
}
