# 卫星测高记录中的全球平均海平面变化

[返回模块地图](../README.md#模块地图)

## 先跑一条已知加速度的序列

```sh
moon run cmd/sealevel --target js -- --demo
moon run cmd/sealevel --target js -- --file=slr_sla_gbl_free_ref_90.csv --baseline=1993,2012 --detail
```

第一条命令生成 1993–2022 年的合成序列。以 1993 年为起点，第 t 年的海平面为 2t + 0.05t² 毫米。拟合得到的加速度应为 0.10 毫米/年²。第二条命令读取本地文件，默认输出首行 JSON 摘要，`--detail` 追加逐年记录。

## 准备数据

可从 [NOAA 卫星测高实验室](https://star.nesdis.noaa.gov/sod/lsa/SeaLevelRise/LSA_SLR_timeseries.php) 获取[已去除年周期的全球参考卫星序列](https://star.nesdis.noaa.gov/sod/lsa/SeaLevelRise/slr/slr_sla_gbl_free_ref_90.csv)，保留其标题、列名和空格。该产品覆盖南北纬 66° 之间，应用逆气压计改正，未加入冰川均衡调整。它无法直接给出某个海岸相对当地陆地的海平面变化。

也可用 `decimal_year,gmsl_mm` 两列 CSV，依次为十进制年和相对统一参考面的海平面异常（毫米）。年份须在 1800 至 3000 年之间，严格递增，同一时次只允许一行。数值列留空表示缺测，绝对值要求小于 1,000 毫米。使用普通十进制数字，不带引号。文件为 UTF-8，最多 8 MiB、100,000 条数据。自备序列的单位、基准和季节信号处理由使用者核对。

## 年均、基期与趋势

[计算接口](../sealevel/levels.mbt)提供 `parse(text)` 和 `estimate(epochs, first=1993, last=2012, detail=true)`。已有时序可直接传入 `Epoch` 数组，字段为 `decimal_year` 和可缺测的 `level_mm`。

1. 同一行若有多颗卫星，同时有效的测量先求算术平均。按十进制年把每年等分为 12 段，分别求有效时次均值，再对 12 段等权平均，减小采样密度变化的影响。各段按十进制年划分，与公历月边界略有差异。
2. 每段至少需要一个有效时次。年内覆盖不足或整年缺测，`level_mm` 和 `anomaly_mm` 留空。`covered_bins` 和 `valid_epochs` 分别统计有值的时段数和时次数。默认以 1993–2012 年的年均值为参考，`--baseline` 含两端年份。基期内任何一年缺失都会拒绝计算。
3. `change_mm` 为最后和最早两个有效年均值之差。至少 3 个有效年份时，`linear_mm_per_year` 给出年均值对实际年份的等权最小二乘斜率。至少 10 个有效年份时，另拟合二次曲线，`quadratic_acceleration_mm_per_year2` 为二次项系数的两倍。缺年保留原时间间隔。覆盖和年数门槛属于本工具的分析选择。
4. `anomaly_mm` 为年均值减去基期均值。改变有效基期只改变异常的零点。估计量会受时段、卫星间偏移和自然波动影响，未估算自相关、系统误差和显著性，不能据此推断未来水位。

## 复核

使用 2026 年 12 月 24 日取得的上述 NOAA 表，共 1,557 个时次，其中 100 个有两颗卫星观测。1992 和 2025 年覆盖不完整。1993–2024 年的 32 个完整年给出首末差 **101.148 毫米**，线性趋势 **3.1044 毫米/年**，二次拟合加速度 **0.07730 毫米/年²**。这些值采用上述年度汇总方法，原表表头另列 3.11 毫米/年。数据会随产品修订而变化。

独立用 NumPy 最小二乘复算同一组年均值，斜率和加速度的绝对差均小于 10⁻¹²（各自单位）。[测试](../sealevel/levels_wbtest.mbt)还覆盖时次重叠、部分年度缺测、缺年和基期不足。

[NOAA 数据使用说明](https://star.nesdis.noaa.gov/sod/lsa/SeaLevelRise/LSA_productspolicy.php)

Altimetry data are provided by the NOAA Laboratory for Satellite Altimetry.
