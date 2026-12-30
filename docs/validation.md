# Reproduce the published comparisons

[中文复算](#中文复算) · [Implementation map](#implementation-map) · [计算分工](#计算分工)

Use the [source repository](https://github.com/castiel-io/open-ocean-science-platform) with Python 3.10+, Node.js 24 and MoonBit 1.0.0-rc3. Run from the repository root. No Python packages are required.

| Command | Inputs and checks |
|---|---|
| `python scripts/verify_science.py --enso-only` | Offline. Reclassify 922 seasons for each index and check every label against the NOAA snapshot. |
| `python scripts/verify_science.py --download` | All three comparisons. Fetch about 10 MB of pinned inputs into `_build/science`, including GSW-C source. Compile the reference program locally. |
| `python scripts/verify_science.py` | Repeat all three offline with cached files. Use `--cache DIRECTORY` for a different location. |

For the full check use a C compiler (`cc` on Linux or macOS, or an x64 Visual Studio developer shell with `cl` on Windows). The [script](../scripts/verify_science.py) lists each source path and SHA-256. It refuses changed inputs, missing rows, unexpected labels and errors outside the reference tolerances. If an upstream file changes, supply the matching revision by basename in the cache. The script leaves existing files intact. An unavailable revision blocks that comparison.

Push and pull request checks replay the offline classification test. Manually running the [Tests workflow](../.github/workflows/tests.yml) also downloads the water inputs and runs both GSW comparisons.

## What is compared

- **Argo.** Nine [GDAC files](浮标案例与验证.md#从浮标文件到海水物理量) go through the [MoonBit CLI](../cmd/argo/main.mbt) with the atlas enabled. Fourteen profiles include three excluded real-time profiles and one with no eligible levels. The script checks a fingerprint of all 1,734 accepted sample identities, input values and positions. It feeds the same measurements into a separate [GSW-C program](../scripts/gsw_reference.c) and compares the five outputs at every level. The reference calculation checks the 75-term equation's oceanographic funnel. It shares the selected inputs and does not independently decode NetCDF or judge the sensors.
- **Reference casts.** The [pinned GSW-C header](https://github.com/TEOS-10/GSW-C/blob/585a98bc5721cbf17675b4495438c784ba4f8e87/gsw_check_data.h) supplies 98 valid samples from three casts. Only Practical Salinity, in-situ temperature, pressure, longitude and latitude enter [watercheck](../cmd/watercheck/main.mbt). The comparison keeps the five reference columns separate, negating height for positive-down depth. Both water checks use the header's per-function absolute tolerances (`*_ca`).
- **Climate.** The [snapshot](enso-20261224.csv) records the [NOAA CPC ONI](https://www.cpc.ncep.noaa.gov/products/analysis_monitoring/enso/oni/v6/) and [RONI](https://www.cpc.ncep.noaa.gov/products/analysis_monitoring/enso/roni/) ERSSTv6 tables of 2026-12-24, from January 1950 through October 2026. Within each year the numbers are tenths of a degree Celsius in center-month order. C, W and U encode the published blue, red and unmarked cells. Only numbers go to [cmd/enso](../cmd/enso/main.mbt). All 1,844 labels match their tables. The two indices differ in 157 seasons. This checks the [classification rule](../climate/phases.mbt) on published indices. NOAA may revise the live tables.

The table gives maximum absolute differences for the 0.3.0 JS build with Node.js 24 on Windows and the MSVC reference build. Floating-point results depend on the implementation and compiler. The [earlier comparison](浮标案例与验证.md#从浮标文件到海水物理量) records the original run, which used a separate reader and earlier calculation code.

| Property | 1,734 Argo levels | 98 reference samples |
|---|---:|---:|
| Absolute Salinity (g/kg) | 0 | 0 |
| Conservative Temperature (°C) | 1.07e−14 | 2.49e−14 |
| In-situ density (kg/m³) | 6.82e−13 | 6.82e−13 |
| Sound speed (m/s) | 9.09e−13 | 6.82e−13 |
| Depth (m) | 1.99e−10 | 1.74e−9 |

## Implementation map

| Operation | Code to inspect |
|---|---|
| Profiles and water properties | [MoonBit](../pipeline/flow.mbt) reads classic CDF, screens levels and [converts observations](../observations/convert.mbt). The [browser engine](../browser/engine/engine.mbt) compiles to JS. Handwritten [HDF5 code](../browser/platform/src/hdf.js) reads a subset of NetCDF-4 and [the worker](../browser/platform/src/local-worker.js) passes converted Argo records to the engine. |
| Sound rays | The [profile adapter](../browser/platform/modules/profiles/adapter.mbt) calls MoonBit for [refraction](../acoustics/rays.mbt) and [channel reflections](../acoustics/channel.mbt). The workbench's [along-track solver](../browser/platform/src/propagation.js) and [step comparisons](../browser/platform/src/path-run.js) are handwritten JS. [Test the solver](../browser/platform/test/propagation.mjs) with `node browser/platform/test/propagation.mjs`. |
| Climate | [Seasonal classification](../climate/phases.mbt) is MoonBit. The separate [regional comparison](../browser/platform/src/regional-stats.js) uses JS for climatology interpolation, area weighting and period statistics. [Published package consumers](../browser/platform/test/consumers/README.md) recompute seawater properties. |

## 中文复算

下载仓库源码，在根目录运行。需要 Python 3.10 以上、Node.js 24、MoonBit 1.0.0-rc3。完整复算还需要 C 编译器。Windows 可用 Visual Studio 的 x64 开发人员命令行，Linux 和 macOS 使用 `cc`。

1. 离线执行 `python scripts/verify_science.py --enso-only`。程序把[快照](enso-20261224.csv)中以 0.1 °C 为单位的数值交给 MoonBit，另用 NOAA 原表的冷、暖、未标色记录逐月核对。两个指数各 922 季，共 1,844 项。两指数有 157 季分类不同。这里没有从海温格点重算指数。
2. 执行 `python scripts/verify_science.py --download` 复算全部三组结果。首次下载约 10 MB。程序核对每份文件的 SHA-256，在临时目录编译固定版本的 GSW-C。98 个标准点只传入温盐压和经纬度。九份 Argo 文件由当前命令行读取，对照层号、输入及位置的摘要后，将 1,734 层实测输入分别代入两套实现。上表列出本版的最大绝对差，衡量数值一致性，不能推断仪器精度。
3. 缓存齐全后执行 `python scripts/verify_science.py` 即可离线复验。可用 `--cache 目录` 指定缓存。上游文件修订时程序会拒绝替换，需提供匹配[校验清单](../scripts/verify_science.py)的同名版本。任何一项不符均以非零状态退出。

## 计算分工

- **浮标导入。** 手写 [JavaScript](../browser/platform/src/hdf.js) 读取部分 NetCDF-4/HDF5，转换兼容的 Argo 记录。经典 CDF 读取、逐层质控和物性计算走 [MoonBit 流程](../pipeline/flow.mbt)。[支持范围](browser.md#工作台文件与全球网格)。
- **声线。** 单剖面声线和声道反射调用 [MoonBit 声学库](../browser/platform/modules/profiles/adapter.mbt)。多站[沿程传播](acoustics.md#沿程传播)的球面声线求解和步长比较使用手写 JavaScript。
- **气候。** [冷暖季分类](../climate/phases.mbt)使用 MoonBit。区域变化的[气候场插值、面积加权和分期统计](../browser/platform/src/regional-stats.js)使用 JavaScript。四组包复算共用这套区域统计方法。

## Sources and credit

These data were collected and made freely available by the International Argo Program and the national programs that contribute to it. [Argo GDAC](https://doi.org/10.17882/42182) · [Argo](https://argo.ucsd.edu/) · [OceanOPS](https://www.ocean-ops.org/). The index extract credits NOAA Climate Prediction Center. The [GSW-C source and license](https://github.com/TEOS-10/GSW-C/tree/585a98bc5721cbf17675b4495438c784ba4f8e87) are downloaded separately.
