# 佛罗里达群岛海温复验 / Florida Keys SST replay

[中文](#中文) · [English](#english) · [NOAA Coral Reef Watch 日值 / Daily data](https://coralreefwatch.noaa.gov/product/vs/data/florida_keys.txt) · [指标定义 / Variables](https://www.coralreefwatch.noaa.gov/product/vs/description.php)

## 中文

在源码根目录使用 Python 3.10 以上标准库、Node.js 24 和 MoonBit。第一条命令构建公开命令行。第二条只跑合成控制，不需要 NOAA 文件。第三条取回缺失的站点文件，同时核对工作台。第四条在本地重跑命令行对照。

```sh
moon build --target js --release --frozen -j 2
python -B scripts/verify_sst.py --controls-only
python -B scripts/verify_sst.py --download --workbench
python -B scripts/verify_sst.py
```

默认文件为 `_build/science/florida_keys.txt`，也可用 `--source FILE` 指定自行保存的 NOAA 原件。仅 `--download` 取缺项，不覆盖已有文件。上游逐日更新。固定 1985–2025 年各列的 14,975 个日值，按 `date,sst_c` 表头、ISO 日期、四位小数、LF 换行分别核对 SHA-256。追加年份不参与计算。历史修订导致摘要变化时需要匹配的旧快照。

| 采用的海温列 | 热浪次数 / 事件日 | 冷事件次数 / 事件日 | 年均异常 °C/十年 | 冬季异常 °C/十年 |
|---|---:|---:|---:|---:|
| SST@90th_HS | 97 / 1,870 | 0 / 0 | +0.3493 | −0.3448 |
| SST_MIN | 59 / 970 | 14 / 100 | +0.1734 | −1.2609 |

第一列指标取当天 HotSpot 处于区域第 90 百分位的像元海温。第二项取区域最低海温，取值位置可逐日改变。各自用 1985–2014 年建基准，2015–2025 年判定事件，两个指标不能相加。工作台只收录第一项。`--workbench` 比对原值及 −1.5、+0.1 °C 两种模拟温差下的逐日阈值和年度事件统计。

按[项目规则](series.md#用逐日海温识别海洋热浪)独立用整数计算 11 日窗均值与分位数、31 日平滑和闰日插值。连续越阈至少 5 天才计入，两个合格段间最多可并入 2 个有观测日。跨年只在起始年计一次，日数按日期拆分。月有效率至少 80%，各月等权。冬季取上年 12 月和当年 1、2 月，首个完整冬季为 2016 年。事件日趋势只纳入全年完整的年份。用实际年份的两两差分复算含截距最小二乘斜率。对照覆盖命令行三种分析的汇总和明细。仅描述这段记录，未检验趋势显著性，不能用来判断珊瑚白化或预测未来。

## English

Use the [commands above](#中文) from the source root with MoonBit, Node.js 24 and Python 3.10+ (standard library). Run synthetic controls offline with `--controls-only`. Only `--download` fetches missing data. The default cache is `_build/science/florida_keys.txt`. Use `--source FILE` for an existing NOAA file. The script pins each 1985–2025 series independently using SHA-256 of a `date,sst_c` CSV with ISO dates, four decimal places and LF endings. Appended years are ignored. A historical revision requires a matching snapshot.

SST@90th_HS is SST at the pixel selected by the daily regional 90th percentile **HotSpot**. SST_MIN is the regional minimum. Pixel locations can change. Fit each 1985–2014 baseline separately. The table reports 2015–2025 heat and cold event counts / days, then annual and DJF anomaly slopes in °C per decade. Do not combine event counts. The workbench covers only the first indicator. Its two nonzero offsets are simulations.

The independent check uses fixed-point daily thresholds, calendar-aware runs and least-squares slopes from pairwise year differences. It compares detailed heatwaves, extremes and SST trends with the public CLI. Months require at least 80% coverage. DJF uses the previous December, so only 2016–2025 have complete winters. Event-day trends require complete years. See the [series method](series.md), [Hobday et al. 2016](https://doi.org/10.1016/j.pocean.2015.12.014) and [event categories](https://doi.org/10.5670/oceanog.2018.205). Slopes are descriptive. The replay does not test significance, forecast trends or measure coral bleaching.
