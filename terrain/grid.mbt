///|
/// A 3 by 3 patch of terrain elevations, in metres relative to sea level.
struct Grid {
  values : Array[Double]
}

///|
/// All reported depths are positive downward. min_m and max_m refer only to
/// submerged cells. margin_m is the shallowest depth minus the deepest sample
/// when all nine cells are submerged. It is a screening measure.
pub struct Check {
  levels : Int32
  wet_cells : Int32
  deepest_m : Double?
  nearest_m : Double?
  min_m : Double?
  max_m : Double?
  margin_m : Double?
  status : String
}

///|
/// Supply nine elevations in metres, west to east, rows south to north.
/// Remove source-specific no-data sentinels before use. All nine cells must
/// be present. An elevation below zero is treated as submerged.
pub fn Grid::new(elevations_m : Array[Double]) -> Grid raise {
  guard elevations_m.length() == 9 else { fail("expected nine elevations") }
  for z in elevations_m {
    guard z >= -12000 && z <= 10000 else { fail("invalid elevation") }
  }
  { values: elevations_m.copy(), }
}

///|
/// Compare accepted depth samples with the patch. A mixed or dry grid
/// takes precedence over the depth check. Use the original data quality
/// flags, sampling locations and higher-resolution bathymetry for review.
pub fn Grid::check(self : Grid, depths_m : Array[Double]) -> Check raise {
  let mut deepest = 0.0
  for z in depths_m {
    guard z >= 0 && z <= 12000 else { fail("expected finite depth in metres") }
    deepest = deepest.max(z)
  }
  let mut wet = 0
  let mut low = 12000.0
  let mut high = 0.0
  for z in self.values {
    if z < 0 {
      wet += 1
      low = low.min(-z)
      high = high.max(-z)
    }
  }
  let status = if wet == 0 {
    "dry"
  } else if wet < 9 {
    "mixed"
  } else if depths_m.is_empty() {
    "no_valid_profile"
  } else if deepest < low {
    "above_all_nine"
  } else {
    "check"
  }
  {
    levels: depths_m.length(),
    wet_cells: wet,
    deepest_m: if depths_m.is_empty() {
      None
    } else {
      Some(deepest)
    },
    nearest_m: if self.values[4] < 0 {
      Some(-self.values[4])
    } else {
      None
    },
    min_m: if wet == 0 {
      None
    } else {
      Some(low)
    },
    max_m: if wet == 0 {
      None
    } else {
      Some(high)
    },
    margin_m: if wet == 9 && !depths_m.is_empty() {
      Some(low - deepest)
    } else {
      None
    },
    status,
  }
}

///|
/// Ties at half an arcminute go to the even grid index.
fn grid_index(degrees : Double) -> Int32 {
  let x = degrees * 60.0
  let lower = x.floor().to_int()
  let f = x - lower.to_double()
  if f > 0.5 || (f == 0.5 && lower % 2 != 0) {
    lower + 1
  } else {
    lower
  }
}

///|
/// Prepare WGS84 coordinates for an ETOPO1 nearest-neighbour multipoint
/// request. The first nine points surround the nearest one-minute node.
/// Point ten is the observation itself. Reject a patch crossing a pole.
pub fn etopo1_points(lon : Double, lat : Double) -> Array[Point] raise {
  let site : Point = { lon, lat, }
  site.validate()
  let col = grid_index(lon)
  let row = grid_index(lat)
  guard row > -5400 && row < 5400 else { fail("grid would cross a pole") }
  let points : Array[Point] = []
  for j in 0..<3 {
    for i in 0..<3 {
      let x = col + i - 1
      let wrapped = if x > 10800 {
        x - 21600
      } else if x < -10800 {
        x + 21600
      } else {
        x
      }
      points.push({
        lon: wrapped.to_double() / 60.0,
        lat: (row + j - 1).to_double() / 60.0,
      })
    }
  }
  points.push(site)
  points
}

///|
fn elevation(value : Json) -> Double raise {
  match value {
    Number(z, ..) => z
    String(s) => {
      guard s.length() > 0 && s.length() <= 40 else { fail("invalid sample") }
      for c in s {
        guard (c >= '0' && c <= '9') ||
          c == '-' ||
          c == '+' ||
          c == '.' ||
          c == 'e' ||
          c == 'E' else {
          fail("missing or invalid sample")
        }
      }
      @string.parse_double(s)
    }
    _ => fail("missing sample")
  }
}

///|
/// Validate a local ArcGIS getSamples response to etopo1_points(). The
/// caller selects the ETOPO1 bedrock layer and nearest-neighbour sampling.
/// The response alone cannot establish the source layer or interpolation.
pub fn etopo1(text : String, lon : Double, lat : Double) -> Grid raise {
  guard text.length() <= 65536 else { fail("sample response too large") }
  let points = etopo1_points(lon, lat)
  let doc = parse_bounded(text)
  guard doc is { "samples": Array(samples), .. } && samples.length() == 10 else {
    fail("expected ten terrain samples")
  }
  let elevations = Array::make(10, 0.0)
  let seen = Array::make(10, false)
  for sample in samples {
    guard sample
      is {
        "locationId": Number(id, ..),
        "location": {
          "x": Number(x, ..),
          "y": Number(y, ..),
          "spatialReference": { "wkid": Number(4326, ..), .. },
          ..
        },
        "resolution": Number(res, ..),
        "value": value,
        ..
      } else {
      fail("invalid geographic sample")
    }
    guard id >= 0 &&
      id < 10 &&
      id == id.floor() &&
      (res - 1.0 / 60.0).abs() <= 1.0e-10 else {
      fail("bad sample index or resolution")
    }
    let k = id.to_int()
    let dx = (x - points[k].lon).abs()
    guard !seen[k] &&
      x.abs() <= 180 &&
      y.abs() <= 90 &&
      dx.min(360.0 - dx) <= 1.0e-8 &&
      (y - points[k].lat).abs() <= 1.0e-8 else {
      fail("unexpected grid location")
    }
    seen[k] = true
    elevations[k] = elevation(value)
  }
  guard elevations[4] == elevations[9] else {
    fail("nearest sample disagrees with centre")
  }
  Grid::new(elevations[:9].to_owned())
}

///|
/// Copy of the validated samples, west to east and then south to north.
pub fn Grid::elevations_m(self : Grid) -> Array[Double] {
  self.values.copy()
}

///|
/// RC3 deprecates the depth label without a replacement. Keep the tighter
/// input limit here instead of accepting the parser default of 128.
#warnings("-deprecated")
fn parse_bounded(text : String) -> Json raise {
  @json.parse(text, reject_duplicate_keys=true, max_nesting_depth=12)
}
