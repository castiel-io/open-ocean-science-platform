# Check nine ocean science examples / 九组海洋科学算例复算

[中文](#中文) · [English](#english) · [Methods / 方法](#methods--方法) · [Data / 数据](#data--数据)

## 中文

在源码根目录运行[核验脚本](verify_applied.py)。需要 Python 3.10 以上、Node.js 24 和 MoonBit 1.0.0-rc3。基础组离线运行，仅用 Python 标准库。脚本以 `--target js --release --frozen` 构建各命令，再用 Node 逐次调用，检查 CSV、JSON 或 JSON Lines 的实际输出。可把 `all` 换成下表任一命令名。

```sh
python -B scripts/verify_applied.py all
python -B scripts/verify_applied.py coastal
python -B scripts/verify_applied.py oxygen --gsw-cache _build/science --download
python -B scripts/verify_applied.py all --gsw-cache _build/science
python -B scripts/verify_applied.py optics --modis-cache _build/modis
```

- 第一条执行九组基础核验，包含 11 次故意给错输入的检查。第三条增加 GSW-C 参照，需 C 编译器。第四条从本地缓存离线复放。第五条需自行提供两个卫星 CSV，格式见下方。可在 `all` 中同时传入两个缓存目录。
- 标准输出是一份 JSON。`calls` 包含被正确拒绝的 `rejected` 次调用。`max_abs` 与 `tolerance` 分别给出各量的实测最大绝对差及验收容差。`argv_sha256` 按顺序对每次命令参数的紧凑 JSON 数组和换行做 SHA-256，方便区分输入。未指定的可选检验在 `summary` 内标为 `skipped`。
- 任一已选项目失败返回 1，其余项目继续独立运行。脚本参数用错返回 2。若发现数值偏差，先单跑对应命令，核对数据版本、单位与失败调用序号。无效物理参数应让底层命令返回 2 并给出诊断。

## English

Run the [verifier](verify_applied.py) at the source root with Python 3.10+, Node.js 24 and MoonBit 1.0.0-rc3. The basic run is offline and uses the Python standard library. Each command is built with `--target js --release --frozen`. Node runs the command for every case. The verifier parses its CSV, JSON or JSON Lines output.

Use the commands above. Replace `all` with any name from the table to isolate one group. The basic run covers nine groups including 11 deliberate input errors. The third command adds GSW-C and requires a C compiler. The fourth replays from cache. The fifth uses two reader-supplied satellite CSVs. Both cache options may be combined with `all`.

The JSON on stdout lists `calls` including expected rejections (`rejected`), the largest absolute errors (`max_abs`) and their acceptance limits (`tolerance`). The `argv_sha256` digest covers each ordered argument vector as a compact JSON array followed by a newline. Optional comparisons without a cache are marked `skipped` in `summary`. A failed group leaves the others running and gives exit code 1. Invalid verifier arguments give exit code 2. For a mismatch, rerun that group and check input version, units and the reported call number. Negative tests expect the underlying command to exit with code 2 and a diagnostic.

## Methods / 方法

| Command | Independent check / 独立核验 |
|---|---|
| [waves](../docs/series.md) | Bracket the wave number and use a complex-step derivative for group velocity. Check flux, deep and shallow limits, and one `NA` depth. 波数区间求根，复步长求群速。核对能流、深浅水极限和越界空值。 |
| [coastal](../docs/coastal.md) | Composite Simpson integration of reciprocal speed and inverse depth, 8,192 slices per segment. The default path and 17 new paths give 122 segments. Compare hydrostatic pressure and signed wind setup. 公开默认剖面加 17 条新剖面，每段 8,192 等分做辛普森积分，分别核对走时、气压和有向风增水。 |
| [currents](../docs/currents.md) | Evaluate an analytical space-time field at 8 points in two 5 × 5 frames. Compare a two-hour track with a spherical rhumb line. Test missing cells. 两帧合成流场的 8 点解析值、跨日界线两小时恒向线及缺测格点。未使用 OSCAR 分析流场。 |
| [drift](../docs/drift.md) | Check oil mass at 25 times, Stokes force balance, settling, surfacing and neutral buoyancy. At the equatorial date line use zero current, no initial error, K = 2 m²/s, 24 steps of 600 s and seed 42. Compare 4,096 sample displacements with variance 2Kt and check radii about the reported center by haversine distance. 复算油团质量和微塑料垂向轨迹。集合从赤道日界线出发，无流，初始位置和速度无误差，K = 2 m²/s，24 步各 600 秒，首种子 42。按报告中心重算分位半径及均方根半径。 |
| [carbonate](../docs/carbonate.md) | 50-digit Newton iteration on the carbonate to bicarbonate ratio. Check three carbon species, pH, CO₂, aragonite and changes in 99 new cases, 198 equilibria. Cross SP 20, 35, 40 with 9, 25, 33 °C and initial DIC 1,750–2,250 by 50. TA equals initial DIC + 300. Add 100 µmol/kg. All concentrations are in µmol/kg. 50 位十进制，以碳酸根与碳酸氢根之比求解。SP 取 20、35、40，温度取 9、25、33 °C，初始 DIC 从 1,750 到 2,250 每次加 50，TA 比 DIC 高 300，再加碳 100，浓度单位均为 μmol/kg。 |
| [oxygen](../docs/oxygen.md) | Six published GSW examples, both concentration units and the strict hypoxia threshold. Optional GSW-C checks two grids of 169 water samples each and 164 published levels. 6 个官方示例、单位换算、阈值等号。可选 GSW-C 参照见下方。 |
| [optics](../docs/optics.md) | A 48-month demo and a new 204-month series. Use 45-digit decimal medians and attenuation, testing missing months, zero baselines and 80% coverage. 复核 48 月演示和 204 月新序列，包括缺测、零基准、八成覆盖率和衰减。可另传卫星数据。 |
| [estuary](../docs/estuary.md) | Union rational intervals and isolated points along 36 new transects of 128 stations each. Check salinity gradients and fractions by station. Prescribe the flows first and recover them from salinity and volume balances. 36 条新测线，各 128 点，含跳段、域外和等号。按有理数裁剪、合并区间，核对逐站分类及预设的两层流量。 |
| [offshore](../docs/series.md) | Split a fixed variance between 5 s and 10 s components. Check finite and deep water, pure bands, zero wind and the eightfold power change. 双频带及纯单频带，复算有限水深与深水能流、零风速和风速翻倍的八倍功率。 |

[Dynamic references / 动力学](applied_dynamics.py) · [Chemical references / 化学](applied_chemistry.py) · [Optics and estuary / 光学与河口](applied_transects.py)

An additional zero-current 2 × 2 grid includes 100 m initial position error and 0.1 m/s constant velocity error. At 14,400 s the model predicts 2,141,200 m² per coordinate. This second test uses population variance with a fixed ensemble of 4,096, while the diffusion-only test uses sample variance. The acceptance interval of 0.90–1.10 is a regression check for the two fixed cases.

另测两行两列的静止流场。位置、恒定速度和扩散三项的理论方差相加，每个方向为 2,141,200 m²。固定种子的 4,096 个成员按总体方差计算。单独测试扩散使用样本方差。两例允许与理论值相差 10%，只检验这两个设定。

The second oxygen grid crosses practical salinities 0, 5, 10, 15, 20, 25, 30, 32, 34, 35, 36, 38, 40 with potential temperatures −2, −1, 0, 1, 3, 6, 10, 15, 20, 25, 30, 35, 40 °C. Densities are fixed at 1025 kg/m³, input oxygen at 150 μmol/kg. On each of the two measured temperature and salinity profiles the extra oxygen inputs cycle through 0, 1.8, 2, 2.2, 8, 15 mg/L. All imposed oxygen inputs are synthetic.

第二组氧溶解度网格采用上列 13 组盐度与 13 组位温的全部组合。两条实测水柱只提供温盐等物理量，逐层循环输入六个合成氧浓度，用来复核单位换算和低氧阈值。

The sets are specified here. Equal sample counts do not establish that the original unpublished inputs were the same. The current-field exercise uses synthetic data. The OSCAR analysis fields are outside this run. These comparisons test numerical consistency only. Use official services for hazard warnings.

原文未逐项列出输入的批次均按上表重新构造。数量相同也无法确认历史输入一致。这些核对只衡量数值一致性，不能推断真实环境中的预报精度或替代官方预警。

## Data / 数据

- **GSW-C** · The [existing input list](verify_science.py) pins the public source revision and SHA-256 values. `--download` fetches only six missing files for the oxygen reference. Compile in an x64 Visual Studio developer shell on Windows or use `cc` on Linux/macOS. Changed cache files fail before compilation. Keep the matching versions in a separate cache. 沿用[公开复算指南](../docs/validation.md)的编译环境与摘要，首次仅取六份 GSW-C 文件。已有文件不会被覆盖，摘要不匹配时停止本项编译。
- **Oxygen / 溶解氧** · Use the [GSW examples](https://www.teos-10.org/pubs/gsw/html/gsw_O2sol_SP_pt.html). The new 13 × 13 grid spans SP 0–40 and potential temperature −2 to 40 °C at equal spacing, inclusive. The [South Pacific](../docs/argo-5900400.csv) and [North Atlantic](../docs/argo-6902746.csv) casts supply SP, SA, temperature and pressure. Synthetic oxygen is (53 × i) mod 401 µmol/kg for zero-based row i, grid first, followed by both casts. 温盐网格两端都取，剖面以公开 CSV 的温盐压为输入，重新求位温和密度。网格在前、剖面在后，观测值取从零起算的行号乘 53 除以 401 的余数，单位 μmol/kg。
- **Carbonate / 碳酸盐** · Chemical constants follow the same surface model and the equations in [Dickson et al., chapter 5](https://www.ncei.noaa.gov/access/ocean-carbon-acidification-data-system/oceans/Handbook_2007/Chapter5.pdf) and [Mucci](https://doi.org/10.2475/ajs.283.7.780). 使用相同模型假设，独立求解平衡。未做海洋实测验证。
- **MODIS** · Export one point from [chlorophyll](https://erddap.riddc.brown.edu/erddap/info/erdMH1chlamday/index.html) and [Kd490](https://erddap.riddc.brown.edu/erddap/info/erdMH1kd490mday/index.html) as ERDDAP `.csv`. Save `erdMH1chlamday.csv` and `erdMH1kd490mday.csv` under `--modis-cache`. Select 36.8125° N, 122.104164° W, January 2003 through December 2019, one row per month. Retain the two header lines below and keep each file at or below 64 KiB. Empty fields and `NaN` denote missing values. 取同一点连续 204 个月，保留 UTC 时间、坐标、列名、单位和缺测，文件各不超过 64 KiB。2003–2012 年为基期。输出列出 2013–2019 年达到两倍的月份、未判定月份数和输入摘要。文件来源与历史版本须另行核对。

```text
time,latitude,longitude,chlorophyll
UTC,degrees_north,degrees_east,mg m-3

time,latitude,longitude,k490
UTC,degrees_north,degrees_east,m-1
```

The optional CSV adapter checks format, units, calendar continuity and coordinates. It reports input digests, flagged months and undecided counts for 2013–2019 against the 2003–2012 baseline. Verify product provenance and revision separately. This adapter was exercised on simulated exports only. The historical count of 18 satellite months remains unverified.

卫星 CSV 读取只用模拟导出表完成过测试。本次没有取到真实像元序列，原文 18 个异常月仍待复核。
