# Reproduce the public time series

[中文复算](#中文复算) · [Series guide](../docs/series.md) · [Sea ice](../docs/seaice.md) · [Sea level](../docs/sealevel.md) · [Exact requests and hashes](series_sources.json)

Use the full source checkout with `cmd`, `browser` and `scripts`. Run from its root with Python 3.10+, Node.js 24 and MoonBit 1.0.0-rc3. No extra Python packages are needed. The [driver](verify_series.py) builds the relevant command-line programs in JS release mode with `--frozen`, calls Node and checks the results with separate Python calculations.

~~~sh
python -B scripts/verify_series.py
python -B scripts/verify_series.py waves --download
python -B scripts/verify_series.py selection --download
python -B scripts/verify_series.py residual --download
python -B scripts/verify_series.py all --download --out first.json
python -B scripts/verify_series.py all --out replay.json
~~~

Without a case name, the default is `offline` or `all` when `--download` is present. The first command works offline from the [workbench extracts](../browser/platform/modules/earthlab/SOURCES.md). The next three fetch only the missing inputs for one comparison. `all` includes the offline run and all six source comparisons. A first full run needs 40 small public files and may take several minutes. Requests are sequential with at least two seconds between transfers. A complete cache allows offline replay.

| Case | Data and calculation |
|---|---|
| `offline` | Convert the workbench heat, ice and sea level samples to CLI inputs, then independently check annual values, trends, baselines and missing data. |
| `waves` | NDBC station 44013, 2024 [standard meteorology](https://www.ndbc.noaa.gov/data/historical/stdmet/44013h2024.txt.gz) and [spectra](https://www.ndbc.noaa.gov/data/historical/swden/44013w2024.txt.gz). Pair at identical UTC minutes. Omit tied peaks from peak-period pairs. Report separate counts and absolute differences for Hm0, Tp and Tm02. Check wind power density at sensor height and deep-water wave power per metre of crest. |
| `selection` | [CO-OPS](https://api.tidesandcurrents.noaa.gov/api/prod/) hourly heights for 8443970, 1612340 and 9447130 in 2023. Fit 7 and 12 constituents over 60 days, select on 7 more days, refit over 67 days, score the next four weeks separately and advance 28 days. Missing hours retain their positions. |
| `residual` | 1612340, 8518750, 8724580 and 9447130. Observations from 1 January to 7 March 2024, hourly predictions for 1–7 March. All tide requests use MLLW, GMT and metres. Residuals are observed minus predicted. Forecast bias has the opposite sign. Check each eligible hour and adjacent pairs within each station. |
| `heat` | NOAA NCEI annual basin tables. Match calendar years and subtract 0–700 m anomalies from 0–2,000 m anomalies for the globe and both hemispheres. Compare 2005–2025 and keep the full-record trends separate. Differences use ZJ. The two inputs overlap and the uncertainty of the difference requires covariance information. |
| `ice` | NSIDC Sea Ice Index v4, 24 monthly tables, November 1978 through November 2026. Keep missing extent and area separate. Check 1981–2010 and 1991–2020 baselines. The JSON highlights September in the north and February in the south. |
| `level` | NOAA global reference missions with the annual signal removed. Combine simultaneous readings before averaging within 12 equal decimal-year bins. Compare 1993–2024 complete years with the workbench. Fit the linear trend and twice the quadratic coefficient independently. |

## Inputs and interpretation

The default cache is `_build/series-cache`. Select another directory with `--cache DIRECTORY`. A reader can supply files there by the exact names in [the manifest](series_sources.json). Keep both `.gz` files compressed. Their SHA-256 checks use decompressed bytes. Other downloads use the original bytes. The repository sample uses LF line endings for the check. A forecast JSON alone does not identify the station or vertical datum. The manifest pairs its exact query and content digest. The heat table headings also omit depth.

Downloads require `--download`. Existing files are never replaced. A provider update, a changed response format or a mismatched cache can all change the digest. Keep earlier inputs and check the query and revision before comparing. HTTP failures and digest failures are reported separately. A failed comparison does not prevent the other cases from running.

Output goes to stdout or a new UTF-8 JSON file selected with `--out`. Each case reports `pass`, `source_unavailable` or `failed`. The command exits nonzero if any requested case is incomplete. Inspect `reason`, `checked_sha256`, `replay_sha256` and `toolchain` with the results. Counts are computed from the observations.

The [reference checks](series_reference.py) solve normal equations with pivoting on these fixed tidal windows. The MoonBit implementation uses streaming QR. The [climate checks](series_climate.py) refit from the supplied samples. Ordinary numeric comparisons use the larger of an absolute tolerance of 1e−9 in the reported units and a relative tolerance of 1e−11. The maximum power differences must also be below 1e−11 W/m² for wind and 2e−10 W/m for waves. The checks cover arithmetic on shared observations. They cannot establish sensor accuracy, forecast suitability or energy production.

## 中文复算

使用含 `cmd`、`browser` 和 `scripts` 的完整源码。在仓库根目录使用 Python 3.10 以上、Node.js 24 和 MoonBit 1.0.0-rc3。直接运行开头第一条命令，就能用工作台自带数据离线复算热含量、海冰和海平面。脚本按需编译 JS 发布版命令行程序，不需要第三方 Python 包。

未指定单项时，带 `--download` 默认复算全部项目，省略则只复算内置气候样本。首次完整复算用上方 `all --download` 命令。最多顺序下载 40 份公开文件，前后两次传输至少间隔 2 秒。也可把 `all` 换成下列单项。默认缓存为 `_build/series-cache`，可以加 `--cache 目录`，按[清单](series_sources.json)中的文件名放入已有原件。两份 NDBC 压缩文件保留 gzip 格式，校验解压后的字节。其余下载校验原始字节。仓库样本统一换行为 LF 后校验。备齐缓存后去掉 `--download` 即可断网重算。

- `waves` 按 UTC 年月日时分精确配对 44013 站 2024 年气象和波谱。并列峰不选唯一主峰。分别统计有效波高、主峰周期和过零周期与站表的差异，另查风功率密度和深水波浪能流。
- `selection` 使用 2023 年 8443970、1612340、9447130 三站。按 60 天训练、7 天验证、28 天留出，逐窗核对分潮选型、分周误差和有效小时。Python 单独求解最小二乘方程。`residual` 使用 2024 年 1 月 1 日至 3 月 7 日四站实测，按 3 月 1–7 日逐小时预报分别计算官方和模型余水位。两项均用 MLLW、GMT、米制。余水位为实测减预报。
- `heat` 在共有年份逐年计算 0–2,000 米减 0–700 米的热含量距平，分别列全球、北半球和南半球结果。缺少协方差时不推算差值的标准误。`ice` 复核 1978 年 11 月至 2026 年 11 月南北半球的 24 份月表及两组基期。`level` 先合并同历元卫星读数，再对照 1993–2024 年完整年份和工作台数据。

每次请为 `--out` 指定新的文件名，也可省略该参数直接查看 JSON。`source_unavailable` 表示缺文件、获取受阻或输入摘要不符。`failed` 表示执行或数值校验失败。只要任一请求的项目未完成，程序就以非零状态退出，其他项目继续检查。上游修订或响应格式调整均可能改变摘要，原缓存不会被覆盖。应同时检查数据版本、工具版本和各项结果。数值一致只能说明本批数据上的计算吻合。

## Data credits

[NOAA National Data Buoy Center](https://www.ndbc.noaa.gov/) · [NOAA CO-OPS](https://api.tidesandcurrents.noaa.gov/api/prod/) · [NOAA NCEI, Accession 0164586](https://doi.org/10.7289/V53F4MVP) · [Fetterer et al., Sea Ice Index, Version 4, NSIDC](https://doi.org/10.7265/a98x-0f50)

Altimetry data are provided by NOAA Laboratory for Satellite Altimetry.
