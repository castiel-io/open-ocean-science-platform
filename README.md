<a id="tethys--开放海洋科学平台"></a>

# Tethys · Open Ocean Science Platform

**English** · [简体中文](README.zh-CN.md) · [JavaScript package](#javascript-package) · [MoonBit library](#moonbit-library)

[![Release](https://img.shields.io/github/v/release/castiel-io/open-ocean-science-platform)](https://github.com/castiel-io/open-ocean-science-platform/releases/latest) [![npm](https://img.shields.io/npm/v/%40castiel-io%2Ftethys)](https://www.npmjs.com/package/@castiel-io/tethys) [![mooncakes](https://img.shields.io/badge/mooncakes-0.2.1-6845c4)](https://mooncakes.io/docs/castiel-io/tethys) [![Tests](https://github.com/castiel-io/open-ocean-science-platform/actions/workflows/tests.yml/badge.svg)](https://github.com/castiel-io/open-ocean-science-platform/actions/workflows/tests.yml)

**[▶ Live demo](https://castiel-io.github.io/open-ocean-science-platform/)** · Select **Globe**. Click the ocean to search nearby Argo observations, or a marker to open a profile. Available in English and Simplified Chinese. No installation required.

Tethys brings the ocean into your browser. Use measured temperature and salinity profiles to trace acoustic rays in 3D, then reproduce the calculation from the command line. The MoonBit core targets JavaScript, WebAssembly GC and native code.

[![Drag the launch angle to update the 3D rays and acoustic chart](browser/platform/demo.gif)](https://castiel-io.github.io/open-ocean-science-platform/)

[Still image](browser/platform/preview.png) · [Workbench guide](browser/platform/README.md) · [Quick start](#quick-start) · [Module map](#module-map) · [Use your own data](#use-your-own-data) · [Validation](#validation)

<a id="快速运行"></a>

## Quick start

**[Open the globe](https://castiel-io.github.io/open-ocean-science-platform/).** The workbench follows your browser’s preferred language. Chinese locales open in Simplified Chinese and all other locales open in English. Use the selector beside **File** to choose **English**, **中文** or **Auto**. When browser storage is available, the workbench remembers your choice.

**Continue an experiment.** Under **File**, choose **Save experiment** to download a JSON file. Use **Open experiment** to recalculate the saved view. Keep your original files for local data. The JSON includes filenames, checksums, station details and numerical checks. **Copy scene link** works for built-in and published observations. Anyone with the link can read the scene settings. On-demand profiles require a connection.

Switch from **Surface** to **Seafloor** to see bathymetry. The workbench includes 31 profiles at 29 sites. The website offers [20 more profiles](browser/platform/data/nearby.json) on demand. Select a marker by date and depth if several overlap.

Zoom in with **Seafloor** selected. Around each of the 49 sites, the global map gives way to a 192 km regional grid and a 52 × 44.8 km [local seabed model](browser/platform/modules/relief/SOURCES.md). The Mariana Trench profile 5905672 / 129 reaches 1,982 m. The model places the seabed at 10,376 m. The dark interval below the profile shows where observations end.

**Try the date line.** Click an unmarked part of the globe, enter longitude `180`, latitude `0` and radius `100` km, then select **5903565 / 1**. This July 2011 cast has 906 usable levels down to 1,794.16 m. Export the profile to keep the query point, distance, source and checksums. The site searches a global Argo index snapshot by area. Index-only records link to the original files at Argo GDAC. Their depth coverage and compatibility are unknown until import. The v0.1.0 download does not include this search.

Open **Acoustics → Refracted rays**. Change the launch angle and scrub the timeline to see how the ray bends. Pausing or changing the speed of the replay leaves the waves moving at their own pace. The view scales depth for readability. Reflections follow the selected model’s boundaries, which are independent of the 3D terrain.

In the online workbench, open **Data → Joint analysis → Multi-station section**. Run the North Atlantic example, then click a station and depth to see which observations support the section. The South Indian Ocean example shows why a gap can leave the total transport blank. [Station selection, interpolation and reference pressure](browser/platform/README.md#多站断面) are documented with the sample results.

**Follow a sound ray.** Open **Acoustics → Along-track propagation**. Across the North Atlantic line, the gold ray uses all three casts and the dashed ray holds the first profile fixed. At the same 434 km range they finish about 308 m apart in depth. Switch to **Arctic slope · One cast** to isolate a bottom reflection. [Model, assumptions and verification](docs/acoustics.md#沿程传播).

**Compare January conditions.** In **Climate & Ice → Regional change**, click a year to see where Argo floats sampled the North Atlantic. Compare two periods at six pressure levels. At 100 dbar the January temperature anomaly was 0.784 °C higher in the 2015–2024 sample than in 2005–2014. Each cell has just one or two profiles per January. [Sampling and limitations](browser/platform/data/regional.md) · [Reproduce the comparison using npm and mooncakes](browser/platform/test/consumers/README.md).

In **Data → Joint analysis**, choose **Run joint analysis** to compare how much of each station’s vertical range error comes from inside and below the mixed layer. Your files stay in your browser. The workbench reads a subset of NetCDF-4/HDF5 and can display eligible global grids as [heat maps on the globe](docs/browser.md#工作台文件与全球网格).

**[Download the v0.2.1 single-file workbench](https://github.com/castiel-io/open-ocean-science-platform/releases/download/v0.2.1/Tethys.html)** and open it in a modern WebGL 2 browser. For global catalog searches and on-demand casts, use the live site. The built-in experiments run offline. New Argo imports, joint analysis and section replay fetch two verified GSW-C tables on demand. For offline use of those features, [build locally with the lookup tables](browser/platform/README.md#构建单页).

### JavaScript package

Install the zero-dependency ES module from [npm](https://www.npmjs.com/package/@castiel-io/tethys). It includes TypeScript declarations and runs in Node.js 24+ and modern browsers. For offline installation, [download the v0.1.0 archive](https://github.com/castiel-io/open-ocean-science-platform/releases/download/v0.1.0/tethys-0.1.0.tgz).

```sh
npm i @castiel-io/tethys
```

Save these four lines as `sample.mjs` and run `node sample.mjs` with Node.js 24.

```js
import { evaluateBatch, fields } from '@castiel-io/tethys'
const sample = Float64Array.of(35, 10, 1000, 30)
const values = await evaluateBatch(sample, { backend: 'js' })
console.log(Object.fromEntries(fields.map((key, i) => [key, values[i]])))
```

Each input row holds Absolute Salinity (g/kg), ITS-90 in-situ temperature (°C), sea pressure (dbar) and latitude (°, north positive), in that order. Apply quality control and convert Practical Salinity to Absolute Salinity first. Each row returns Conservative Temperature, in-situ density, potential density anomaly σ₀, sound speed, thermal expansion coefficient, saline contraction coefficient and depth. This sample gives **1,031.31 kg/m³** and **1,505.94 m/s** for density and sound speed. [Browser ES module example](browser/package/README.md#browser-modules) · [Package API and build](browser/package/README.md) · [Output units and batch processing](docs/browser.md#多线程批量计算海水物性)

### MoonBit library

Add Tethys from [mooncakes](https://mooncakes.io/docs/castiel-io/tethys) in an existing MoonBit project. You get 29 library packages without the CLI, web app or datasets.

```sh
moon add castiel-io/tethys@0.2.1
```

[Calculate sound speed](README.mbt.md#a-first-calculation) · [Seawater API](https://mooncakes.io/docs/castiel-io/tethys/seawater) · [Download the library ZIP](https://github.com/castiel-io/open-ocean-science-platform/releases/download/v0.2.1/castiel-io-tethys-0.2.1.zip)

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

The same assumption overestimates range at one site and underestimates it at the other. [Observations, formula and reproduction steps](docs/浮标案例与验证.md#垂直声程)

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

**Check BGC-Argo pH uncertainties.** From a source checkout, run `moon run cmd/phcheck --target js --release --frozen -- BD1902489_001.nc` on a local B profile. It flags a possible nitrate error formula in pH metadata, even at QC 1. [Evidence, sample files and reproduction](docs/argo-ph.md).

To rerun saved experiments, use Python 3.10+, Playwright and Edge or Chrome. Save two experiments with **File → Save experiment** and place the [v0.2.1 workbench](https://github.com/castiel-io/open-ocean-science-platform/releases/download/v0.2.1/Tethys.html) in the repository root.

```sh
python scripts/replay_experiments.py --workbench Tethys.html --out results north.json south.json
```

Use a new output directory. Pass each original data file with `--input` if required. The command checks each experiment independently and exits with a nonzero status if any fail. The standalone file cannot load online-only casts.

<a id="模块地图"></a>

## Module map

- **Climate and extremes.** Compare decades of global ocean heat content trends by depth, reproduce historical El Niño and La Niña classifications and detect marine heatwaves and cold spells against a 30-year daily baseline.
- **Observations and quality control.** Search the global Argo index by region and time, reconstruct float tracks and inspect temperature, salinity and pressure level by level. Chunked search was tested on an index of [3.46 million file records](docs/浮标案例与验证.md#水层与地形核查).
- **Thermodynamics and stratification.** Convert observations to TEOS-10 Absolute Salinity and Conservative Temperature, use the 75-term specific volume approximation for density and sound speed, and derive mixed layer depth and heat content.
- **Currents, water masses and internal waves.** Build hydrographic sections, estimate mixing fractions, locate potential fronts and compute relative geostrophic transport and internal wave modes.
- **Tides and waves.** Fit tidal constituents to observed water levels and backtest forecasts week by week. Solve the finite-depth dispersion relation to model changes in wave height and group speed near shore.
- **Underwater acoustics and 3D terrain.** Trace refracted rays, model multipath reflections and transmission loss, stitch bathymetric grids at multiple resolutions and project layers, sections and rays into a common Earth-centered coordinate system.

The modules work independently or share a set of quality-controlled observations. Joint analysis records station selection criteria, file identities and parameters. Original level indices and reasons for missing values remain available for review. The module guides are in Chinese.

| Task | MoonBit source | Guide |
|---|---|---|
| Search the float index and reconstruct tracks | [catalog](catalog) · [profiles](profiles) | [Station selection and indexing](docs/argo.md) |
| Read NetCDF and check observation quality | [argo](argo) · [pipeline](pipeline) | [Files and quality control](docs/argo.md#直接读取-argo-文件) |
| Calculate salinity, temperature, density, sound speed and stratification | [salinity](salinity) · [seawater](seawater) · [column](column) | [Seawater properties](docs/profiles.md) |
| Compare observations across cycles and depths | [changes](changes) · [observations](observations) | [Fixed-depth comparisons](docs/profiles.md#比较两处相同深度的海水) |
| Build sections and estimate geostrophic currents, transport and internal wave modes | [hydro](hydro) · [modes](modes) | [Hydrography and dynamics](docs/hydro.md) |
| Calculate refraction, boundary reflections and transmission loss | [acoustics](acoustics) | [Acoustic models](docs/acoustics.md) |
| Analyze waves, tides and ocean climate events | [waves](waves) · [tides](tides) · [climate](climate) · [series](series) | [Time series](docs/series.md) |
| Compare long-term changes in global sea level and polar sea ice | [sealevel](sealevel) · [seaice](seaice) | [Altimetry](docs/sealevel.md) · [Sea ice](docs/seaice.md) |
| Track particles in currents and simulate oil spills, drift and microplastic settling | [currents](currents) · [drift](drift) | [Currents](docs/currents.md) · [Drift experiments](docs/drift.md) |
| Estimate tsunami travel times and storm surge, and analyze estuarine plumes | [coastal](coastal) · [estuary](estuary) | [Coastal experiments](docs/coastal.md) · [Estuaries](docs/estuary.md) |
| Explore surface acidification scenarios and compare oxygen, hypoxic layers and water column structure across BGC-Argo cycles | [carbonate](carbonate) · [oxygen](oxygen) | [Carbonate equilibria](docs/carbonate.md) · [Dissolved oxygen](docs/oxygen.md) · [Compare two cycles](docs/oxygen.md#同一浮标跨周期比较) · [Workbench examples](browser/platform/README.md#实测溶解氧) |
| Locate the chlorophyll a maximum and compare it with oxygen, temperature and density on paired BGC-Argo levels | [oxygen](oxygen) · [argo](argo) | [Gulf of Mexico profile](docs/oxygen.md#叶绿素与垂向生态结构) |
| Compare the 1% light depth, PAR attenuation and chlorophyll maximum in two measured profiles | [optics](optics) · [argo](argo) | [Baffin Bay and the Mediterranean](docs/optics.md#实测光照与叶绿素) |
| Calculate underwater light and screen for chlorophyll anomalies | [optics](optics) | [Ocean optics](docs/optics.md) |
| Compare wind power density and wave energy flux | [series](series/energy.mbt) · [offshore](cmd/offshore) | [Offshore energy](docs/series.md#海上风能和波浪能) |
| Check depths, stitch spherical terrain and project layered data | [terrain](terrain) · [globe](globe) · [surface](surface) | [3D globe](docs/globe.md) |
| Reproduce sections in a browser and compute seawater properties in parallel | [engine](browser/engine) · [bulk](bulk) | [Browser and Worker APIs](docs/browser.md) |

<a id="使用自己的数据"></a>

## Use your own data

<a id="从浮标文件开始"></a>

### Start with an Argo file

Use Node.js 24 and a local Argo core profile. The `cmd/argo` command, `browser/argo.mjs` and the corresponding Worker accept CDF-1 or CDF-2. The workbench can first convert compatible NetCDF-4 profiles to CDF-1. This example uses cycle 1 of float 5900400.

```sh
moon run cmd/argo --target js -- --levels D5900400_001.nc
```

The JSON Lines output shows accepted observations and rejection reasons for individual levels. Calculating properties such as Absolute Salinity also requires [GSW-C lookup tables](docs/argo.md#从温盐压观测计算海水性质).

[Get a sample file](docs/argo.md#直接读取-argo-文件) · [Reproduce a section from a catalog](docs/browser.md#从目录复算一条断面) · [Use observed water levels and sea temperatures](docs/series.md)

<a id="在浏览器中调用"></a>

### Call the browser module

Serve the contents of `node_modules/@castiel-io/tethys/` at `/package/` on your site, including the `_build/` directory. Use HTTPS or localhost. In a `<script type="module">`, pass the files selected by the user as an array of `File` objects.

```js
import { analyze } from '/package/index.mjs'
const rows = await analyze({ files, levels: true })
```

The browser processes these files locally. To run from a source checkout, build with `moon build browser/engine --target js --release` and import `./browser/argo.mjs` from the repository root. [Batch processing and Worker interfaces](docs/browser.md)

<a id="验证结果"></a>

## Validation

Five seawater properties were compared with GSW-C across [1,734 quality-controlled levels and 98 reference samples](docs/浮标案例与验证.md#从浮标文件到海水物理量). All [1,844 seasonal classifications](docs/series.md#连续几个季节才标记暖段) computed from the published ONI and RONI indices matched the NOAA historical tables used for the comparison.

In [two first-cycle BGC-Argo profiles](docs/oxygen.md#nitrate-at-the-oxygen-minimum), float 5904655 recorded nitrate at the pressure of its lowest oxygen reading. Float 1902489 had no matching nitrate sample.

The table records tests with MoonBit 1.0.0-rc3 and Node.js 24. The Tests badge at the top shows the latest automated status.

| Runtime | Passed | Reproduce |
|---|---:|---|
| WebAssembly GC | 362 / 362 | `moon test --target wasm-gc` |
| JavaScript | 365 / 365 | `moon test --target js` |
| Windows native | 362 / 362 | `moon test --target native` |
| Browser modules under Node.js | 54 / 54 | [Build and run module tests](docs/browser.md#在浏览器本地计算) |

The backends share tests. Independent numerical comparisons use GSW-C and public observations. See [Argo examples and validation](docs/浮标案例与验证.md) and the module guides for sample sets, limitations and errors.

<a id="许可"></a>

## License

[Version 0.2.1](https://github.com/castiel-io/open-ocean-science-platform/releases/tag/v0.2.1) · [Citation metadata](CITATION.cff). Cite the datasets you use separately.

The source code is licensed under the [Apache License 2.0](LICENSE). Third-party observations, lookup tables and reference materials retain their own terms. See [data and reproducibility](docs/浮标案例与验证.md#数据与复现).
