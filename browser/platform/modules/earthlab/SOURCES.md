# 气候、潮位与海冰示例数据

[数值样本](samples.json)取自 2026 年 12 月 24 日访问的以下产品。构建时只读取本地文件。示例采用固定时间窗，数据提供方后续修订可能改变结果。原始数据的使用条件由各提供方规定。图表和推算由 Tethys 生成，未获数据提供方背书。数据提供方不保证这些加工结果的准确性或适用性，不得据此导航或发出预警。

- `tide` 取自 [NOAA CO-OPS 小时水位](https://api.tidesandcurrents.noaa.gov/api/prod/)。站号为 1612340、8518750、8724580 和 9447130。各站从 2024 年 1 月 1 日 00 时至 3 月 7 日 23 时按 UTC 逐小时排列，基准 MLLW，单位为米。仅保留质量标记 `0,0` 且有读数的值，其余以 `null` 占位。3 月 1–7 日留作独立检验。
- `sst` 取自 [NOAA Coral Reef Watch，Florida Keys](https://coralreefwatch.noaa.gov/product/vs/data/florida_keys.txt) 的 `SST@90th_HS` 列。按日排列，单位为 °C，含 1985–2014 年基期及 2015–2025 年分析期。
- `enso` 依次为 NOAA/NWS Climate Prediction Center 的 [ONI v6](https://www.cpc.ncep.noaa.gov/products/analysis_monitoring/enso/oni/v6/) 和 [RONI v6](https://www.cpc.ncep.noaa.gov/products/analysis_monitoring/enso/roni/)。以三个月滑动季的中心月排序，范围为 1950 年 1 月至 2026 年 10 月，单位为 °C。冷暖阶段先在完整样本上分类，再截取所选时间窗。
- `heat` 取自 Levitus 等（2017），NOAA NCEI，[Accession 0164586](https://doi.org/10.7289/V53F4MVP)。截取 2005–2025 年 [0–700 m](https://www.ncei.noaa.gov/data/oceans/woa/DATA_ANALYSIS/3M_HEAT_CONTENT/DATA/basin/yearly/h22-w0-700m.dat) 和 [0–2,000 m](https://www.ncei.noaa.gov/data/oceans/woa/DATA_ANALYSIS/3M_HEAT_CONTENT/DATA/basin/yearly/h22-w0-2000m.dat) 年表。每行按年份、全球、北半球和南半球排列，每项热含量异常后接标准误，单位为 10²² J。显示时换算为 ZJ。
- `levels` 取自 [NOAA Laboratory for Satellite Altimetry 全球海平面异常](https://star.nesdis.noaa.gov/sod/lsa/SeaLevelRise/slr/slr_sla_gbl_free_ref_90.csv) 的去周年信号序列。保留 1993–2024 年的十进制年份和同历元卫星任务的有效值均值，单位为毫米。Altimetry data are provided by the NOAA Laboratory for Satellite Altimetry.
- `ice` 取自 Fetterer、Knowles、Meier、Savoie、Windnagel 与 Stafford（2025），[Sea Ice Index, G02135, Version 4](https://doi.org/10.7265/a98x-0f50)，National Snow and Ice Data Center。截取 1978 年 11 月至 2026 年 11 月的两极同月海冰范围和面积，单位为百万平方千米。按半球和月份分组，行内依次为年份、范围、面积及原数据集编号的数字部分。缺测以 `null` 表示，两个指标分别计算。比较基期为 1981–2010 年。

波浪变形与海上能源采用合成算例，未使用观测表。
