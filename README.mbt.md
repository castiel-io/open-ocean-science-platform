# Tethys for MoonBit

Compute seawater properties, read Argo profiles and trace sound through a stratified ocean. The module contains 29 library packages. It has no third-party MoonBit dependencies and includes no command-line programs, web assets or data downloads.

[Interactive ocean workbench](https://castiel-io.github.io/open-ocean-science-platform/) · [Source and validation](https://github.com/castiel-io/open-ocean-science-platform/tree/v0.3.1)

## A first calculation

Use moonc 1.0.0-rc3 or later. Run this in your project directory.

```sh
moon add castiel-io/tethys@0.3.1
```

To use the [library archive](https://github.com/castiel-io/open-ocean-science-platform/releases/download/v0.3.1/castiel-io-tethys-0.3.1.zip), extract its contents into `library/` beside your project directory `example/`. Put `members = ["library", "example"]` in a `moon.work` file in their parent directory. In `example/moon.mod`, add `"castiel-io/tethys@0.3.1"` to the `import` block.

In the calling package's `moon.pkg`, import the package you need.

```moonbit
import {
  "castiel-io/tethys/seawater",
}
```

Keep `pkgtype(kind: "executable")` in the main package. Put the following in `main.mbt` and run `moon run .` from that package.

```moonbit
fn main {
  match @seawater.state(35.0, 10.0, 1000.0) {
    Some(water) => println(water.speed_m_s)
    None => println("Input outside supported range")
  }
}
```

The inputs are Absolute Salinity in g/kg, **Conservative Temperature** in °C and sea pressure in dbar. The expected sound speed is approximately 1506.40 m/s. Unlike the JavaScript batch API, this function takes Conservative Temperature directly. The input checks do not establish that every point lies inside the TEOS-10 oceanographic funnel.

## Where to start

- `seawater`, `salinity`, `column` and `modes` cover properties, vertical structure and internal waves.
- `argo`, `catalog` and `pipeline` read profiles, query index data and run quality control.
- `acoustics`, `hydro`, `currents`, `drift` and `tides` cover propagation, sections and time-dependent analyses.

Bring your own observations and supply the pinned GSW-C tables for atlas-based salinity conversions. See the [module map](https://github.com/castiel-io/open-ocean-science-platform/blob/v0.3.1/README.md#module-map) and [Argo guide](https://github.com/castiel-io/open-ocean-science-platform/blob/v0.3.1/docs/argo.md) for file formats and assumptions.
