# 水文断面和内波复算 · Hydrography and internal waves

从仓库根目录运行。需要 MoonBit 1.0.0-rc3、Node.js 24、Python 3.10+ 标准库，以及具备数学库的 C 编译器（Windows 使用 x64 开发者终端中的 `cl`，其他平台使用 `cc`）。[水文说明](../docs/hydro.md)列出 CLI 字段，[多站示例](../browser/platform/README.md)给出三条公开测线。

Run at the repository root with MoonBit 1.0.0-rc3, Node.js 24, Python 3.10+ and a C compiler (`cl` in an x64 developer shell on Windows or `cc` elsewhere). No Python packages are needed. See the [CLI guide](../docs/hydro.md) and [three public transects](../browser/platform/README.md).

## 运行 · Run

已有缓存时跳过下载。下两条命令会联网准备各自的完整示例集，范围大于本复算所需的九份 Argo 文件和七份 GSW-C 文件。两份清单使用 GDAC 原始字节，浏览器包内删减过的文件不会通过校验。

Skip preparation if the caches already exist. These optional online commands fetch larger example sets. This check needs only nine original GDAC files and seven GSW-C files. Redacted browser copies have different digests.

```sh
python -B scripts/verify_science.py --download
node browser/platform/build.mjs --download
```

以下步骤离线运行。第一条只用合成数据。每次复算前重新构建 CLI。

Run the checks offline. The first command uses synthetic inputs only. Rebuild the CLI before each comparison.

```sh
python -B scripts/test_verify_hydro.py -v
moon build cmd/hydro --target js --release --frozen -j 2
python -B scripts/verify_hydro.py
```

`--platform` 默认为 `_build/platform/inputs`，`--cache` 默认为 `_build/science`。前者须含 [profiles](../browser/platform/data/profiles.json) 和 [transects](../browser/platform/data/transects.json) 中下表所用的原文件，后者须含 [PINS](verify_science.py) 中全部非 NC 文件。全部 SHA-256 通过后才会在临时目录编译 [GSW-C 接口](hydro_reference.c)。成功时输出一份 JSON，失败时非零退出。输入摘要按下列站号顺序和 GSW-C 文件名升序，将各文件小写十六进制摘要以 LF 连接后计算 SHA-256。

`--platform` points to the original files from both manifests, default `_build/platform/inputs`. `--cache` points to the non-NC entries of `PINS`, default `_build/science`. The checker verifies every digest before compiling the GSW-C bridge in a temporary directory. It emits one JSON report on success and exits nonzero on failure. The input identity hashes LF-separated lowercase SHA-256 strings in station order below followed by GSW-C filename order.

## 输入和计数 · Inputs and counts

按顺序使用 `6904086, 6904087, 2900782, 5904676, 5904679, 5900400, 6902746, 6902757, 6902771`。仅 2900782 为第 10 周期，其余为第 1 周期。固定 CDF-1 读取器按主剖面的调整值、质控、误差和原层号取样，逐站有效层数为 `228, 176, 0, 498, 427, 55, 109, 110, 109`。

The station order above uses cycle 10 for 2900782 and cycle 1 otherwise. The fixed CDF-1 reader uses primary adjusted samples, QC, errors and original level indices. The empty station retains its position. All section depths are metres, all pressure bounds are dbar.

| 复算 / Check | 条件 / Design | 本组计数 / Expected coverage |
| --- | --- | --- |
| [断面和锋面 / Sections and fronts](hydro_sections.py) | 前五站 / first five, depths `0,10,50,100,200,500,700,900,1200,2000`. CT, SA, ρ, σ₀ thresholds per km `0.005,0.0005,0.001,0.001` | 每个方向每变量 / per order and field, 13 eligible, 27 unavailable. Hits `5,1,2,2` |
| 站间估计 / Between stations | Above four fields plus sound speed, fractions `0.25,0.5,0.75`, limit 200 km, assumed standard uncertainties `0.1,0.2,0.3,0.4,0.5` attached to stations | 每个方向 / per order, 600 = 195 linear + 105 missing + 300 blocked |
| [地转流和输运 / Geostrophy](hydro_transport.py) | Pairs 1–2 and 4–5, 12 flow targets in both orders. Four transport reference pressures `700,150,10,750`. See `TARGETS` and `BOUNDS` | 两方向合计 / both orders together, 34 valid + 22 missing layers |
| 三条测线 / Transects | `6902746→6902757→6902771`, `6904086→6904087`, `5904676→5904679`. Reference 700, edges `10,50,100,300,700`. Two depth lists and both orders | 12 runs. Forward totals +5.59938, +0.13468, null Sv. Last pair has only +0.94851 Sv at 300–700 dbar |
| [定深网格 / Objective maps](hydro_regions.py) | First two stations, 15 × 13 cells, `5..12°E, 77..80°N`, depths `0,10,100,200`. CT, SA, σ₀ backgrounds `6,35,27`. Signal SD 2, error SD 0.2, scale 75 km, radius 120 km | 两方向合计 / both orders together, 1,440 estimated + 3,240 sparse |
| 水团 / Mixing | First seven, assumed (SA, CT) vertices `(33,−1), (36.5,−1), (35.5,15)` in both orders | 不重复计层 / counted once, 1,493 = 1,337 inside + 156 outside |
| [内波 / Waves](hydro_modes.py) | First seven, `200–400, 140–260, 20–150, 0–100` m, 3 modes, 65 samples. Wavelengths `0.01,1,3,5,10,50,100,1000` km | 28 windows = 8 solved + 9 nonpositive N² + 6 outside + 4 no data + 1 gap. 24 modes × 8 = 138 valid + 54 short |

## 如何理解结果 · Interpretation

- 按原层独立线性插值，反转站序应反转有符号梯度和相对输运，同时保留缺测。每个目标压到参考压都重新积分标准比容异常，使用两站等压面平均深度的层厚。另在连续段上同时插入六个目标压的线性 SA、CT，用 GSW-C 的 PCHIP（最大步长 1 dbar）复算。`maxPchipSensitivityMPerS` 反映离散方法差异，不能当成实测流速误差。
- 用球面弧长选站、弦长构造高斯相关，将两站协方差分解成和、差两个方向。水团用有理数消元和质量闭合复核。`estimateSameInputs` 和 `fractionSameInputs` 使用 CLI 给出的物性，其余对照使用独立 GSW-C 输入。
- 逐层传递位移和导数，以底部位移过零及节点数确定模态。按正频率对波数作五点中心差分核对群速，采用 42 位十进制精度和相对步长 10⁻⁴。另检验 19 个错误请求及两类合法但应留空的请求。
- 这些对照只检验固定样本和指定模型。端元、阈值、误差与参考压是假设，不能据此确认真实锋面、水团来源、绝对输运或已观测到的波列。这里没有执行浏览器交互或地图渲染。

The reference independently interpolates original levels, reintegrates each dynamic height and checks sign reversal, missing values and mean isobar thickness. A separate GSW-C PCHIP comparison inserts all six target pressures together by linear SA and CT interpolation on the continuous branch, with a maximum step of 1 dbar. `maxPchipSensitivityMPerS` measures discretization sensitivity.

Surface arcs select neighbors. Chords set Gaussian correlations. The two-station covariance is solved in a sum/difference basis. Rational elimination checks the mixing fractions and tracer closure. `estimateSameInputs` and `fractionSameInputs` isolate the algebra using CLI properties. The other comparisons start with GSW-C states.

Layer matrices propagate displacement and slope. Terminal zeros and node counts identify modes. A five-point wavenumber derivative with 42 decimal digits and relative step 10⁻⁴ checks group speed. The CLI must reject 19 malformed or unsupported requests and preserve missing results in two valid controls.

These cases test the specified model on fixed inputs. Assumed endmembers, thresholds, errors and reference pressures cannot establish actual fronts, water origins, absolute transport or observed waves. Browser interaction and rendering are outside this check.
