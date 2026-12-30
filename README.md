<a id="tethys--开放海洋科学平台"></a>

# Tethys · Open Ocean Science Platform

**English** · [简体中文](https://github.com/castiel-io/open-ocean-science-platform/blob/main/README.zh-CN.md)

Tethys is an open-source workbench for oceanographers to analyze observations and reproduce calculations. For example, MoonBit uses a float’s temperature and salinity measurements to calculate sound speed at each depth and trace a sound ray through the water.

**[Open the workbench](https://castiel-io.github.io/open-ocean-science-platform/)** (no installation needed), choose **Acoustics → Refracted rays** and change the launch angle from **3°** to **5°** to see whether the ray turns within the measured depth range.

The workbench and the [MoonBit library on Mooncakes](#moonbit-library) are both at **0.3.1**. For batch seawater calculations in JavaScript, use the separately versioned [npm package 0.1.0](#javascript-package).

[![Drag the launch angle to update the 3D rays and acoustic chart](https://raw.githubusercontent.com/castiel-io/open-ocean-science-platform/main/browser/platform/demo.gif)](https://castiel-io.github.io/open-ocean-science-platform/)

[Still image](https://raw.githubusercontent.com/castiel-io/open-ocean-science-platform/main/browser/platform/preview.png) · [Workbench guide](https://github.com/castiel-io/open-ocean-science-platform/blob/main/browser/platform/README.md) · [Quick start](#quick-start) · [Module map](#module-map) · [Use your own data](#use-your-own-data) · [Validation](#validation)

<a id="快速运行"></a>

## Quick start

**Try one measurement.** Choose **Acoustics → Refracted rays** and keep station **5900400 / 1** at 3°. The upper and lower turning depths are 838.5 m and 1,556.1 m. At 5°, the upper value changes to 392.9 m. The lower value shows a dash because the ray reaches the deepest observation (about 1,727 m) before it turns. Pause, then choose **File → Save experiment**. Reopen the file to repeat the calculation. The [source profile and numerical checks](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/casts-and-paths.md) explain which levels support the result.

**Find nearby floats.** [Open the workbench](https://castiel-io.github.io/open-ocean-science-platform/) and select **Globe**. Click the ocean to search nearby observations or a marker to open a measured profile. The workbench follows your browser’s preferred language. Chinese locales open in Simplified Chinese and all other locales open in English. Use the selector beside **File** to choose **English**, **中文** or **Auto**. When browser storage is available, the workbench remembers your choice.

**Continue an experiment.** Under **File**, choose **Save experiment** to download a JSON file. Use **Open experiment** to recalculate the saved view. Keep your original files for local data. The JSON includes filenames, checksums, station details and numerical checks. **Copy scene link** works for built-in and published observations. Anyone with the link can read the scene settings. On-demand profiles require a connection.

Switch from **Surface** to **Seafloor** to see bathymetry. The workbench includes 31 profiles at 29 sites. The website offers [20 more profiles](https://github.com/castiel-io/open-ocean-science-platform/blob/main/browser/platform/data/nearby.json) on demand. Select a marker by date and depth if several overlap.

Zoom in with **Seafloor** selected. Around each of the 49 sites, the global map gives way to a 192 km regional grid and a 52 × 44.8 km [local seabed model](https://github.com/castiel-io/open-ocean-science-platform/blob/main/browser/platform/modules/relief/SOURCES.md). The Mariana Trench profile 5905672 / 129 reaches 1,982 m. The model places the seabed at 10,376 m. The dark interval below the profile shows where observations end.

**Try the date line.** Click an unmarked part of the globe, enter longitude `180`, latitude `0` and radius `100` km, then select **5903565 / 1**. This July 2011 cast has 906 usable levels down to 1,794.16 m. Export the profile to keep the query point, distance, source and checksums. The site searches a global Argo index snapshot by area. Index-only records link to the original files at Argo GDAC. Their depth coverage and compatibility are unknown until import. The v0.1.0 download does not include this search.

Open **Acoustics → Refracted rays**. Change the launch angle and scrub the timeline to see how the ray bends. Pausing playback also stops idle wave animation. Playback speed controls the experiment timeline. The view scales depth for readability. Reflections follow the selected model’s boundaries, which are independent of the 3D terrain.

In the online workbench, open **Data → Joint analysis → Multi-station section**. Run the North Atlantic example, then click a station and depth to see which observations support the section. The South Indian Ocean example shows why a gap can leave the total transport blank. [Station selection, interpolation and reference pressure](https://github.com/castiel-io/open-ocean-science-platform/blob/main/browser/platform/README.md#%E5%A4%9A%E7%AB%99%E6%96%AD%E9%9D%A2) are documented with the sample results.

**Follow a sound ray.** Open **Acoustics → Along-track propagation**. Across the North Atlantic line, the gold ray uses all three casts and the dashed ray holds the first profile fixed. At the same 434 km range they finish about 308 m apart in depth. Switch to **Arctic slope · One cast** to isolate a bottom reflection. [Model, assumptions and verification](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/acoustics.md#%E6%B2%BF%E7%A8%8B%E4%BC%A0%E6%92%AD).

**Compare January conditions.** In **Climate & Ice → Regional change**, click a year to see where Argo floats sampled the North Atlantic. Compare two periods at six pressure levels. At 100 dbar the January temperature anomaly was 0.784 °C higher in the 2015–2024 sample than in 2005–2014. Each cell has just one or two profiles per January. [Sampling and limitations](https://github.com/castiel-io/open-ocean-science-platform/blob/main/browser/platform/data/regional.md) · [Reproduce the comparison using npm and mooncakes](https://github.com/castiel-io/open-ocean-science-platform/blob/main/browser/platform/test/consumers/README.md).

In **Data → Joint analysis**, choose **Run joint analysis** to compare how much of each station’s vertical range error comes from inside and below the mixed layer. Your files stay in your browser. The workbench reads a subset of NetCDF-4/HDF5 and can display eligible global grids as [heat maps on the globe](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/browser.md#%E5%B7%A5%E4%BD%9C%E5%8F%B0%E6%96%87%E4%BB%B6%E4%B8%8E%E5%85%A8%E7%90%83%E7%BD%91%E6%A0%BC).

**[Download the v0.3.1 single-file workbench](https://github.com/castiel-io/open-ocean-science-platform/releases/download/v0.3.1/Tethys.html)** and open it in a modern WebGL 2 browser. For global catalog searches and on-demand casts, use the live site. Built-in experiments, including the five preset propagation routes, run offline. New Argo imports, joint analysis, section replay and custom propagation routes fetch two verified GSW-C tables on demand. For offline use of those features, [build locally with the lookup tables](https://github.com/castiel-io/open-ocean-science-platform/blob/main/browser/platform/README.md#%E6%9E%84%E5%BB%BA%E5%8D%95%E9%A1%B5).

### JavaScript package

Install the zero-dependency ES module from [npm](https://github.com/castiel-io/open-ocean-science-platform/blob/main/browser/package/README.md). It includes TypeScript declarations and runs in Node.js 24+ and modern browsers. For offline installation, [download the v0.1.0 archive](https://github.com/castiel-io/open-ocean-science-platform/releases/download/v0.1.0/tethys-0.1.0.tgz).

```sh
npm i @castiel-io/tethys@0.1.0
```

Save these four lines as `sample.mjs` and run `node sample.mjs` with Node.js 24.

```js
import { evaluateBatch, fields } from '@castiel-io/tethys'
const sample = Float64Array.of(35, 10, 1000, 30)
const values = await evaluateBatch(sample, { backend: 'js' })
console.log(Object.fromEntries(fields.map((key, i) => [key, values[i]])))
```

Each input row holds Absolute Salinity (g/kg), ITS-90 in-situ temperature (°C), sea pressure (dbar) and latitude (°, north positive), in that order. Apply quality control and convert Practical Salinity to Absolute Salinity first. Each row returns Conservative Temperature, in-situ density, potential density anomaly σ₀, sound speed, thermal expansion coefficient, saline contraction coefficient and depth. This sample gives **1,031.31 kg/m³** and **1,505.94 m/s** for density and sound speed. [Browser ES module example](https://github.com/castiel-io/open-ocean-science-platform/blob/main/browser/package/README.md#browser-modules) · [Package API and build](https://github.com/castiel-io/open-ocean-science-platform/blob/main/browser/package/README.md) · [Output units and batch processing](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/browser.md#%E5%A4%9A%E7%BA%BF%E7%A8%8B%E6%89%B9%E9%87%8F%E8%AE%A1%E7%AE%97%E6%B5%B7%E6%B0%B4%E7%89%A9%E6%80%A7)

### MoonBit library

Add Tethys from [mooncakes](https://mooncakes.io/docs/castiel-io/tethys) in an existing MoonBit project. You get 29 library packages without the CLI, web app or datasets.

```sh
moon add castiel-io/tethys@0.3.1
```

[Calculate sound speed](https://github.com/castiel-io/open-ocean-science-platform/blob/main/README.mbt.md#a-first-calculation) · [Seawater API](https://mooncakes.io/docs/castiel-io/tethys/seawater) · [Download the library ZIP](https://github.com/castiel-io/open-ocean-science-platform/releases/download/v0.3.1/castiel-io-tethys-0.3.1.zip)

In a Git checkout, run `python scripts/check_moon_package.py` to verify the archive contents and try the example on JS and Wasm GC.

### Command line

Install [MoonBit](https://www.moonbitlang.com/download/) (moonc 1.0.0-rc3 or later) and run this example at the repository root.

```sh
moon run cmd/profile
```

The example includes two Argo profiles from the South Pacific and North Atlantic with 164 observation levels in total. It needs no extra data download. It reports mixed layer depth, heat content, the sound speed minimum and round-trip acoustic travel time.

How far off is the estimated range if sound travels from 10 m to 1,000 m and back, and we assume a constant speed of 1,500 m/s?

| Profile | Simulated round-trip time | One-way range error |
|---|---:|---:|
| South Pacific · 5900400 | 1.325984 s | +4.49 m |
| North Atlantic · 6902746 | 1.310072 s | −7.45 m |

The same assumption overestimates range at one site and underestimates it at the other. [Observations, formula and reproduction steps](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/%E6%B5%AE%E6%A0%87%E6%A1%88%E4%BE%8B%E4%B8%8E%E9%AA%8C%E8%AF%81.md#%E5%9E%82%E7%9B%B4%E5%A3%B0%E7%A8%8B)

```sh
# Find a nearby station and trace the turning point of a 3° ray
moon run cmd/profile -- --near=-133,-32,100 --angle 3

# Compare wave height and group speed from deep to shallow water
moon run cmd/waves

# Fit tidal constituents to synthetic water levels and test the next day’s prediction
moon run cmd/tides

# Identify warm and cold episodes in a climate index with gaps
moon run cmd/enso
```

**Check BGC-Argo pH uncertainties.** From a source checkout, run `moon run cmd/phcheck --target js --release --frozen -- BD1902489_001.nc` on a local B profile. It flags a possible nitrate error formula in pH metadata, even at QC 1. [Evidence, sample files and reproduction](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/argo-ph.md).

To rerun saved experiments, use Python 3.10+, Playwright and Edge or Chrome. Save two experiments with **File → Save experiment** and place the [v0.3.1 workbench](https://github.com/castiel-io/open-ocean-science-platform/releases/download/v0.3.1/Tethys.html) in the repository root.

```sh
python scripts/replay_experiments.py --workbench Tethys.html --out results north.json south.json
```

Use a new output directory. Pass each original data file with `--input` if required. The command checks each experiment independently and exits with a nonzero status if any fail. The standalone file cannot load online-only casts.

<a id="模块地图"></a>

## Module map

MoonBit screens observations, computes seawater properties and traces rays in a single profile. It targets JavaScript, WebAssembly GC and native code. The workbench uses handwritten JavaScript for along-track propagation, a subset of HDF5 and regional statistics. [Implementation map](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/validation.md#implementation-map)

- **Climate and extremes.** Compare decades of global ocean heat content trends by depth, reproduce historical El Niño and La Niña classifications and detect marine heatwaves and cold spells against a 30-year daily baseline.
- **Observations and quality control.** Search the global Argo index by region and time, reconstruct float tracks and inspect temperature, salinity and pressure level by level. Chunked search was tested on an index of [3.46 million file records](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/%E6%B5%AE%E6%A0%87%E6%A1%88%E4%BE%8B%E4%B8%8E%E9%AA%8C%E8%AF%81.md#%E6%B0%B4%E5%B1%82%E4%B8%8E%E5%9C%B0%E5%BD%A2%E6%A0%B8%E6%9F%A5).
- **Thermodynamics and stratification.** Convert observations to TEOS-10 Absolute Salinity and Conservative Temperature, use the 75-term specific volume approximation for density and sound speed, and derive mixed layer depth and heat content.
- **Currents, water masses and internal waves.** Build hydrographic sections, estimate mixing fractions, locate potential fronts and compute relative geostrophic transport and internal wave modes.
- **Tides and waves.** Fit tidal constituents to observed water levels and backtest forecasts week by week. Solve the finite-depth dispersion relation to model changes in wave height and group speed near shore.
- **Underwater acoustics and 3D terrain.** Trace refracted rays, model multipath reflections and transmission loss, stitch bathymetric grids at multiple resolutions and project layers, sections and rays into a common Earth-centered coordinate system.

The modules work independently or share a set of quality-controlled observations. Joint analysis records station selection criteria, file identities and parameters. Original level indices and reasons for missing values remain available for review. The module guides are in Chinese.

| Task | MoonBit source | Guide |
|---|---|---|
| Search the float index and reconstruct tracks | [catalog](https://github.com/castiel-io/open-ocean-science-platform/tree/main/catalog) · [profiles](https://github.com/castiel-io/open-ocean-science-platform/tree/main/profiles) | [Station selection and indexing](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/argo.md) |
| Read NetCDF and check observation quality | [argo](https://github.com/castiel-io/open-ocean-science-platform/tree/main/argo) · [pipeline](https://github.com/castiel-io/open-ocean-science-platform/tree/main/pipeline) | [Files and quality control](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/argo.md#%E7%9B%B4%E6%8E%A5%E8%AF%BB%E5%8F%96-argo-%E6%96%87%E4%BB%B6) |
| Calculate salinity, temperature, density, sound speed and stratification | [salinity](https://github.com/castiel-io/open-ocean-science-platform/tree/main/salinity) · [seawater](https://github.com/castiel-io/open-ocean-science-platform/tree/main/seawater) · [column](https://github.com/castiel-io/open-ocean-science-platform/tree/main/column) | [Seawater properties](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/profiles.md) |
| Compare observations across cycles and depths | [changes](https://github.com/castiel-io/open-ocean-science-platform/tree/main/changes) · [observations](https://github.com/castiel-io/open-ocean-science-platform/tree/main/observations) | [Fixed-depth comparisons](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/profiles.md#%E6%AF%94%E8%BE%83%E4%B8%A4%E5%A4%84%E7%9B%B8%E5%90%8C%E6%B7%B1%E5%BA%A6%E7%9A%84%E6%B5%B7%E6%B0%B4) |
| Build sections and estimate geostrophic currents, transport and internal wave modes | [hydro](https://github.com/castiel-io/open-ocean-science-platform/tree/main/hydro) · [modes](https://github.com/castiel-io/open-ocean-science-platform/tree/main/modes) | [Hydrography and dynamics](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/hydro.md) |
| Calculate refraction, boundary reflections and transmission loss | [acoustics](https://github.com/castiel-io/open-ocean-science-platform/tree/main/acoustics) | [Acoustic models](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/acoustics.md) |
| Analyze waves, tides and ocean climate events | [waves](https://github.com/castiel-io/open-ocean-science-platform/tree/main/waves) · [tides](https://github.com/castiel-io/open-ocean-science-platform/tree/main/tides) · [climate](https://github.com/castiel-io/open-ocean-science-platform/tree/main/climate) · [series](https://github.com/castiel-io/open-ocean-science-platform/tree/main/series) | [Time series](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/series.md) |
| Compare long-term changes in global sea level and polar sea ice | [sealevel](https://github.com/castiel-io/open-ocean-science-platform/tree/main/sealevel) · [seaice](https://github.com/castiel-io/open-ocean-science-platform/tree/main/seaice) | [Altimetry](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/sealevel.md) · [Sea ice](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/seaice.md) |
| Track particles in currents and simulate oil spills, drift and microplastic settling | [currents](https://github.com/castiel-io/open-ocean-science-platform/tree/main/currents) · [drift](https://github.com/castiel-io/open-ocean-science-platform/tree/main/drift) | [Currents](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/currents.md) · [Drift experiments](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/drift.md) |
| Estimate tsunami travel times and storm surge, and analyze estuarine plumes | [coastal](https://github.com/castiel-io/open-ocean-science-platform/tree/main/coastal) · [estuary](https://github.com/castiel-io/open-ocean-science-platform/tree/main/estuary) | [Coastal experiments](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/coastal.md) · [Estuaries](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/estuary.md) |
| Explore surface acidification scenarios and compare oxygen, hypoxic layers and water column structure across BGC-Argo cycles | [carbonate](https://github.com/castiel-io/open-ocean-science-platform/tree/main/carbonate) · [oxygen](https://github.com/castiel-io/open-ocean-science-platform/tree/main/oxygen) | [Carbonate equilibria](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/carbonate.md) · [Dissolved oxygen](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/oxygen.md) · [Compare two cycles](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/oxygen.md#%E5%90%8C%E4%B8%80%E6%B5%AE%E6%A0%87%E8%B7%A8%E5%91%A8%E6%9C%9F%E6%AF%94%E8%BE%83) · [Workbench examples](https://github.com/castiel-io/open-ocean-science-platform/blob/main/browser/platform/README.md#%E5%AE%9E%E6%B5%8B%E6%BA%B6%E8%A7%A3%E6%B0%A7) |
| Locate the chlorophyll a maximum and compare it with oxygen, temperature and density on paired BGC-Argo levels | [oxygen](https://github.com/castiel-io/open-ocean-science-platform/tree/main/oxygen) · [argo](https://github.com/castiel-io/open-ocean-science-platform/tree/main/argo) | [Gulf of Mexico profile](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/oxygen.md#%E5%8F%B6%E7%BB%BF%E7%B4%A0%E4%B8%8E%E5%9E%82%E5%90%91%E7%94%9F%E6%80%81%E7%BB%93%E6%9E%84) |
| Compare the 1% light depth, PAR attenuation and chlorophyll maximum in two measured profiles | [optics](https://github.com/castiel-io/open-ocean-science-platform/tree/main/optics) · [argo](https://github.com/castiel-io/open-ocean-science-platform/tree/main/argo) | [Baffin Bay and the Mediterranean](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/optics.md#%E5%AE%9E%E6%B5%8B%E5%85%89%E7%85%A7%E4%B8%8E%E5%8F%B6%E7%BB%BF%E7%B4%A0) |
| Calculate underwater light and screen for chlorophyll anomalies | [optics](https://github.com/castiel-io/open-ocean-science-platform/tree/main/optics) | [Ocean optics](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/optics.md) |
| Compare wind power density and wave energy flux | [series](https://github.com/castiel-io/open-ocean-science-platform/blob/main/series/energy.mbt) · [offshore](https://github.com/castiel-io/open-ocean-science-platform/tree/main/cmd/offshore) | [Offshore energy](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/series.md#%E6%B5%B7%E4%B8%8A%E9%A3%8E%E8%83%BD%E5%92%8C%E6%B3%A2%E6%B5%AA%E8%83%BD) |
| Check depths, stitch spherical terrain and project layered data | [terrain](https://github.com/castiel-io/open-ocean-science-platform/tree/main/terrain) · [globe](https://github.com/castiel-io/open-ocean-science-platform/tree/main/globe) · [surface](https://github.com/castiel-io/open-ocean-science-platform/tree/main/surface) | [3D globe](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/globe.md) |
| Reproduce sections in a browser and compute seawater properties in parallel | [engine](https://github.com/castiel-io/open-ocean-science-platform/tree/main/browser/engine) · [bulk](https://github.com/castiel-io/open-ocean-science-platform/tree/main/bulk) | [Browser and Worker APIs](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/browser.md) |

<a id="使用自己的数据"></a>

## Use your own data

<a id="从浮标文件开始"></a>

### Start with an Argo file

Use Node.js 24 and a local Argo core profile. The `cmd/argo` command, `browser/argo.mjs` and the corresponding Worker accept CDF-1 or CDF-2. The workbench can first convert compatible NetCDF-4 profiles to CDF-1. This example uses cycle 1 of float 5900400.

```sh
moon run cmd/argo --target js -- --levels D5900400_001.nc
```

The JSON Lines output shows accepted observations and rejection reasons for individual levels. Calculating properties such as Absolute Salinity also requires [GSW-C lookup tables](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/argo.md#%E4%BB%8E%E6%B8%A9%E7%9B%90%E5%8E%8B%E8%A7%82%E6%B5%8B%E8%AE%A1%E7%AE%97%E6%B5%B7%E6%B0%B4%E6%80%A7%E8%B4%A8).

[Get a sample file](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/argo.md#%E7%9B%B4%E6%8E%A5%E8%AF%BB%E5%8F%96-argo-%E6%96%87%E4%BB%B6) · [Reproduce a section from a catalog](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/browser.md#%E4%BB%8E%E7%9B%AE%E5%BD%95%E5%A4%8D%E7%AE%97%E4%B8%80%E6%9D%A1%E6%96%AD%E9%9D%A2) · [Use observed water levels and sea temperatures](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/series.md)

<a id="在浏览器中调用"></a>

### Call the browser module

Serve the contents of `node_modules/@castiel-io/tethys/` at `/package/` on your site, including the `_build/` directory. Use HTTPS or localhost. In a `<script type="module">`, pass the files selected by the user as an array of `File` objects.

```js
import { analyze } from '/package/index.mjs'
const rows = await analyze({ files, levels: true })
```

The browser processes these files locally. To run from a source checkout, build with `moon build browser/engine --target js --release` and import `./browser/argo.mjs` from the repository root. [Batch processing and Worker interfaces](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/browser.md)

<a id="验证结果"></a>

## Validation

[![Release](https://img.shields.io/github/v/release/castiel-io/open-ocean-science-platform)](https://github.com/castiel-io/open-ocean-science-platform/releases/latest) [![npm](https://img.shields.io/npm/v/%40castiel-io%2Ftethys)](https://github.com/castiel-io/open-ocean-science-platform/blob/main/browser/package/README.md) [![mooncakes](https://img.shields.io/badge/mooncakes-0.3.1-6845c4)](https://mooncakes.io/docs/castiel-io/tethys) [![Tests](https://github.com/castiel-io/open-ocean-science-platform/actions/workflows/tests.yml/badge.svg)](https://github.com/castiel-io/open-ocean-science-platform/actions/workflows/tests.yml)

[Reproduction index](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/validation.md#reproduction-index) · [Rebuild the January sample](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/january-replay.md) · [Observe where caching helps and hurts](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/performance.md)

Five seawater properties were compared with GSW-C across [1,734 quality-controlled levels and 98 reference samples](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/%E6%B5%AE%E6%A0%87%E6%A1%88%E4%BE%8B%E4%B8%8E%E9%AA%8C%E8%AF%81.md#%E4%BB%8E%E6%B5%AE%E6%A0%87%E6%96%87%E4%BB%B6%E5%88%B0%E6%B5%B7%E6%B0%B4%E7%89%A9%E7%90%86%E9%87%8F). All [1,844 seasonal classifications](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/series.md#%E8%BF%9E%E7%BB%AD%E5%87%A0%E4%B8%AA%E5%AD%A3%E8%8A%82%E6%89%8D%E6%A0%87%E8%AE%B0%E6%9A%96%E6%AE%B5) computed from the published ONI and RONI indices matched the NOAA historical tables used for the comparison.

Run `python scripts/verify_science.py --download` from a source checkout for all three comparisons. Run `python scripts/verify_science.py --enso-only` offline to check the classifications alone. [Prerequisites, inputs, tolerances and reproduction steps](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/validation.md)

In [two first-cycle BGC-Argo profiles](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/oxygen.md#nitrate-at-the-oxygen-minimum), float 5904655 recorded nitrate at the pressure of its lowest oxygen reading. Float 1902489 had no matching nitrate sample.

The table records tests with MoonBit 1.0.0-rc3 and Node.js 24. The Tests badge at the top shows the latest automated status.

| Runtime | Passed | Reproduce |
|---|---:|---|
| WebAssembly GC | 366 / 366 | `moon test --target wasm-gc` |
| JavaScript | 369 / 369 | `moon test --target js` |
| Windows native | 366 / 366 | `moon test --target native` |
| Browser modules under Node.js | 54 / 54 | [Build and run module tests](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/browser.md#%E5%9C%A8%E6%B5%8F%E8%A7%88%E5%99%A8%E6%9C%AC%E5%9C%B0%E8%AE%A1%E7%AE%97) |

The backends share tests. Independent numerical comparisons use GSW-C and public observations. See [Argo examples and validation](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/%E6%B5%AE%E6%A0%87%E6%A1%88%E4%BE%8B%E4%B8%8E%E9%AA%8C%E8%AF%81.md) and the module guides for sample sets, limitations and errors.

<a id="许可"></a>

## License

[Version 0.3.1](https://github.com/castiel-io/open-ocean-science-platform/releases/tag/v0.3.1) · [Citation metadata](https://github.com/castiel-io/open-ocean-science-platform/blob/main/CITATION.cff). Cite the datasets you use separately.

The source code is licensed under the [Apache License 2.0](https://github.com/castiel-io/open-ocean-science-platform/blob/main/LICENSE). Third-party observations, lookup tables and reference materials retain their own terms. See [data and reproducibility](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/%E6%B5%AE%E6%A0%87%E6%A1%88%E4%BE%8B%E4%B8%8E%E9%AA%8C%E8%AF%81.md#%E6%95%B0%E6%8D%AE%E4%B8%8E%E5%A4%8D%E7%8E%B0).
