///|
fn run() -> Unit raise {
  let args = @argparse.Command("optics", options=[
    @argparse.OptionArg(
      "chl",
      long="chl",
      about="Monthly chlorophyll a (mg/m3) from January, comma separated, NA for gaps",
      allow_hyphen_values=true,
      default_values=["demo"],
    ),
    @argparse.OptionArg(
      "kd",
      long="kd",
      about="Monthly Kd at 490 nm (1/m), same months, NA for gaps",
      allow_hyphen_values=true,
      default_values=["demo"],
    ),
    @argparse.OptionArg(
      "start",
      long="start",
      about="First year",
      allow_hyphen_values=true,
      default_values=["2000"],
    ),
    @argparse.OptionArg(
      "baseline",
      long="baseline",
      about="Number of full reference years",
      allow_hyphen_values=true,
      default_values=["3"],
    ),
    @argparse.OptionArg(
      "factor",
      long="factor",
      about="Threshold relative to the calendar month median",
      allow_hyphen_values=true,
      default_values=["2"],
    ),
    @argparse.OptionArg(
      "depth",
      long="depth",
      about="Depth at which to evaluate light in metres",
      allow_hyphen_values=true,
      default_values=["10"],
    ),
    @argparse.OptionArg(
      "bottom",
      long="bottom",
      about="Last depth over which to assume uniform attenuation in metres",
      allow_hyphen_values=true,
      default_values=["100"],
    ),
  ]).parse()
  let chl = args.values["chl"][0]
  let kd = args.values["kd"][0]
  let start = @string.parse_int(args.values["start"][0])
  let baseline = @string.parse_int(args.values["baseline"][0])
  let factor = @string.parse_double(args.values["factor"][0])
  let depth = @string.parse_double(args.values["depth"][0])
  let bottom = @string.parse_double(args.values["bottom"][0])
  let synthetic = chl == "demo" && kd == "demo"
  let pigments : Array[Double?] = []
  let atten : Array[Double?] = []
  if synthetic {
    guard baseline == 3 else { fail("example has 3 reference years") }
    for i in 0..<48 {
      pigments.push(
        if i == 40 {
          Some(3.5)
        } else if i == 43 {
          None
        } else {
          Some(1.0 + (i % 12).to_double() / 20)
        },
      )
      atten.push(if i == 40 { Some(0.25) } else { Some(0.1) })
    }
  } else {
    for item in chl.split(",") {
      pigments.push(
        if item == "NA" {
          None
        } else {
          Some(@string.parse_double(item))
        },
      )
    }
    for item in kd.split(",") {
      atten.push(
        if item == "NA" {
          None
        } else {
          Some(@string.parse_double(item))
        },
      )
    }
  }
  guard start >= 1800 &&
    start <= 3000 &&
    pigments.length() == atten.length() &&
    depth >= 0 &&
    depth <= bottom &&
    bottom > 0 &&
    bottom <= 12000 &&
    @model.screen(pigments, baseline, factor) is Some(events) else {
    fail("monthly data")
  }
  let output : Array[Json] = []
  for i, r in events {
    let optics = match atten[i] {
      None => Json::null()
      Some(k) => {
        guard @model.light([{ bottom_m: bottom, kd_m_inv: k, }], depth)
          is Some(l) else {
          fail("attenuation")
        }
        {
          "fraction": Json(l.transmittance),
          "one_percent_m": match l.one_percent_m {
            Some(x) => Json(x)
            None => Json::null()
          },
        }
      }
    }
    let row : Json = {
      "year": Json(start + i / 12),
      "month": Json(i % 12 + 1),
      "synthetic": Json(synthetic),
      "light": optics,
      "reference": Json(i < 12 * baseline),
      "n": Json(r.reference_count),
      "median_mg_m3": match r.median_mg_m3 {
        Some(x) => Json(x)
        None => Json::null()
      },
      "fold": match r.fold_change {
        Some(x) => Json(x)
        None => Json::null()
      },
      "elevated": match r.elevated {
        Some(x) => Json(x)
        None => Json::null()
      },
    }
    output.push(row)
  }
  for row in output {
    println(row.stringify())
  }
}

///|
fn main {
  run() catch {
    _ =>
      @cli.invalid(
        "Expected paired monthly --chl and --kd lists starting in January with NA for gaps. Check --baseline, --factor, --depth and --bottom.",
      )
  }
}
