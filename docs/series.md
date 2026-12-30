# 潮汐、海浪与海洋气候

[返回模块地图](../README.md#模块地图)

所有命令均从仓库根目录运行。已有观测文件时使用 `cmd/series`。也可先跑[规则波](#海浪进入浅水时波高一定增加吗)、[合成潮位](#用前-60-天水位预测下一天)或[气候指数](#连续几个季节才标记暖段)示例。

## 从本地文件读取潮位、海浪和气候时序

```sh
moon run cmd/series --target js -- --kind=tides observed.json forecast.json
moon run cmd/series --target js -- --kind=backtest --detail station-a.json station-b.json
moon run cmd/series --target js -- --kind=constituents --detail station-a.json
moon run cmd/series --target js -- --kind=waves --detail station.txt
moon run cmd/series --target js -- --kind=wave-events --detail station.txt
moon run cmd/series --target js -- --kind=waves regular.csv
moon run cmd/series --target js -- --kind=enso oni.html roni.html
moon run cmd/series --target js -- --kind=heat --detail h700.txt h2000.txt
```

[时序分析](../series/series.mbt)读取解压后的 UTF-8 文件，每份最多 8 MiB。默认输出一行 JSON 摘要，`--detail` 在其后附逐条记录。程序校验所需字段，未参与计算的气象数据不作质量判定。

- 水位依次传入 CO-OPS 的 `hourly_height` 实测 JSON 和连续整点预报 JSON。请在下载时核对同站、同基准面、GMT 和米制，预报文件本身缺少这些标识。只用预报窗口之前的合格水位拟合，按同一批有效整点分别评估模型和官方预报。
- `backtest` 可同时读 1–8 个不同站的整点实测文件。各站从首个 UTC 时刻起，用前 32 天拟合并检验下一周，按周滑动。时段至少 39 天，缺测不挤压时间轴。`test_offset_hours` 从本站起点计，`tail_hours` 是末尾未满一周的小时数。站内误差按参与评估的小时汇总，无可用周时返回空值。
- `constituents` 读取单站整点实测文件，在相同的 32 天训练及 7 天检验窗口中，比较七分潮模型和增加 MN4、MS4、S4、MK3、M6 的十二分潮模型。`paired` 仅统计两者都有预测和有效实测的小时，按 UTC 公历月份汇总，缺失评分返回空值。`full_fit` 为全期拟合的振幅（米），不参与回测。结果仅用于统计比较。
- 海浪可读 NDBC 历史标准气象表（18 列）。有效波高、主导周期、平均周期和波向分别计数，缺测保留为空。规则波另用表头为 `period_s,depth_m,height_m` 的 CSV 计算波长、波速和能流，不将浮标有效波高当作规则波高。
- `wave-events` 读取单站 NDBC 表，适用于正常波高采样间隔不超过 30 分钟的记录。阈值取本批有效波高的第 95 百分位（升序第 ⌈0.95 × N⌉ 项），等于阈值也计入。相邻有效观测间隔超过 30 分钟或波高低于阈值时分段，缺测不作零值。`span_min` 是首末达标点的时间差，单点为 0。该统计不代表风暴持续时间或预警等级。
- 年度热含量依次传入 [NOAA 全球海盆表](https://www.ncei.noaa.gov/access/global-ocean-heat-content/basin_heat_data.html)的 0–700 m 和 0–2,000 m 文件。表头不含深度，请核对顺序。结果分别给出全球、南北半球在完整时段与共同年份的首末差和等权线性趋势。年度值和标准误换算为 ZJ，趋势单位为 ZJ/年。两个深度范围重叠，不能相加。
- 气候依次传入 CPC 的 ONI v6、RONI v6 两份 HTML 表。按中心月配对，分别标记连续冷暖季，统计分类不同的季节数。网页结构或覆盖期不符时请核对输入。

### 自动选择分潮并检验四周稳定性

```sh
moon run cmd/series --target js -- --kind=tide-selection --detail hourly_height.json
```

输入同一站、同一基准面、GMT 时制和米制的 CO-OPS 逐小时实测水位，时间覆盖 95 天至 100,000 小时。浏览器调用 `analyzeSeries({series: "tide-selection", files: [station], detail: true})`。从首个 UTC 时间戳起每 28 天推进一次。每窗先用 60 天拟合原有 7 分潮和 12 分潮模型，在接下来同一周的相同有效小时比较 RMSE。仅当 12 分潮的 RMSE 比 7 分潮低 10⁻⁹ 米以上（严格大于）才选用 12 分潮。再用前 67 天重新拟合所选模型，逐周检验此后完全留出的 28 天。

训练至少需要 1,152 个有效小时，验证周和各留出周分别至少 135 个。缺测不压缩时间。覆盖不足、拟合或评分失败时对应结果留空。`leads` 按预测第 1–4 周汇总，误差按有效小时等权，偏差为预测减观测。`switches` 仅在两个相邻窗口均成功选型时计数，`tail_hours` 表示尾部不足完整窗口的小时数。该检验用于回顾历史预测偏差，不用于导航或安全决策。

### 用逐日海温识别海洋热浪

```sh
moon run cmd/series --target js -- --kind=marine-heatwaves --detail reference.csv study.csv
```

两个 CSV 均以 `date,sst_c` 开头，日期按 `YYYY-MM-DD` 升序，每日一行，海温单位为 °C。先给同一位置连续完整的 30 个自然年，再给其后的研究期。研究期空值或缺日都将截断事件。浏览器可用 `analyzeSeries({series: "marine-heatwaves", files: [reference, study], detail: true})`。

参考 [Hobday 等的定义](https://doi.org/10.1016/j.pocean.2015.12.014)。在 365 天的年循环上，逐日汇集前后各 5 天的历史海温，求均值和线性插值的第 90 百分位，再做 31 天居中滑动平均。建基准时跳过闰日，应用时取相邻两日的平均值。海温连续至少 5 天超过阈值才计为事件，差值不超过 10⁻¹⁰ °C 时视为未超过，两段合格事件之间最多可合并 2 个有观测的间隔日。持续时间及累计、平均温度异常计入间隔日，摘要的 `above_days` 统计全研究期的超阈值日（含不足 5 天的短段），明细只计本次事件中的超阈值日。温度异常相对逐日历史均值，累计量单位为 °C·日。

### 海洋冷事件、热浪等级与年度统计

```sh
moon run cmd/series --target js -- --kind=marine-extremes --detail reference.csv study.csv
```

沿用上面的逐日海温格式和时间规则。浏览器可将 `series` 设为 `marine-extremes`。分别识别高于第 90 百分位的热浪和低于第 10 百分位的[海洋冷事件](https://essd.copernicus.org/articles/18/7181/2026/)。冷事件的温度异常和累计异常保留原符号。

参照[热浪分级方法](https://doi.org/10.5670/oceanog.2018.205)，对每个达到事件条件的超阈值日，将相对历史均值的温度异常除以当日阈值与均值之差。按 1、2、3、4 倍划入 I–IV 级，4 倍以上仍记 IV 级，冷事件向低温一侧计算。阈值和均值重合、方向异常或温差小于等于 10⁻¹⁰ °C 时，当日不分级。分级边界采用相同的温差容差。

`annual` 按 UTC 公历年列出有效天数和缺测天数，首尾年只覆盖输入日期范围。跨年事件仅在起始年计一次 `starts`，`event_days` 按日期拆分，等于 I–IV 级各自天数 `category_days` 的总和加上未分级日 `ungraded_days` 和合并间隔日 `bridge_days`。明细先列热浪再列冷事件，各自按日期排序。任一超阈值日无法分级时，该事件的 `max_category` 为空。

## 海浪进入浅水时，波高一定增加吗？

```sh
moon run cmd/waves -- --period 10 --height 0.1
```

从 200 米水深处出发，指定规则波周期（秒）与波峰至波谷的高度（米）。默认算例中，波高从 0.100 米降至水深 20 米处的 0.092 米，再升至水深 2 米处的 0.135 米。群速先升后降，每米波峰宽度的能量通量保持约 98.05 W。

[计算函数](../waves/dispersion.mbt)求解有限水深的[线性波色散关系](https://coastalwiki.org/wiki/Shallow-water_wave_theory)，假设波浪垂直于等深线传播，海底缓变，无流、无耗散、无反射。密度取 1,025 kg/m³，重力加速度取 9.80665 m/s²。局部波高超过水深的 10% 或波长的 5% 时输出 NA。[测试](../waves/dispersion_wbtest.mbt)覆盖深浅水极限和能量通量守恒。此模型未模拟破碎或实际海况。

## 用前 60 天水位预测下一天

```sh
moon run cmd/tides -- --hours 24 --residual 0.08
```

[七分潮拟合](../tides/harmonic.mbt)使用合成逐小时水位，最后 24 小时留作检验。输出 CSV 逐时列出水位、预测及误差，末行汇总偏差、平均绝对误差和均方根误差。将 `--residual` 设为 0 可以去掉模型之外的 73 小时周期扰动，设为 0.08 则加入振幅 8 cm 的扰动。`--hours` 可取 1–168。

使用自己的水位序列时，向 `fit` 传入同一时间原点和高程基准的观测，以小时和米为单位。保留缺测造成的时间间隔。模型未做天文和气象订正，仅供方法验证，不能用于航行或预警。

## 连续几个季节才标记暖段？

```sh
moon run cmd/enso -- --values=0.4,0.5,0.7,0.8,0.6,0.5,NA,-0.7,-0.6
```

上面是合成示例。每项代表一个三个月滑动季的指数值（°C），中心月逐月递进，缺失项用 NA 占位。连续至少五季达到 +0.5 °C 或更高时，整段标暖。冷段门槛为 −0.5 °C 或更低。示例中的第 2–6 季标暖，缺测后的两季未达到持续期要求。

[分类函数](../climate/phases.mbt)接受已发布的一位小数指数值。[测试](../climate/phases_wbtest.mbt)覆盖阈值等号、断档和冷暖切换。用 1950 年 1 月至 2026 年 10 月的中心月核对 [NOAA ONI](https://www.cpc.ncep.noaa.gov/products/analysis_monitoring/enso/oni/v6/) 和 [RONI](https://www.cpc.ncep.noaa.gov/products/analysis_monitoring/enso/roni/) 历史表，两套指数共 1,844 个分类与 2026 年 12 月 24 日所取表格的标色一致。两种指数在 157 季的标记不同。近期数值可能修订。该示例复算历史表分类，未从海温网格重算指数。

下载仓库后可[离线复算全部 1,844 项分类](validation.md#中文复算)，无需另存 NOAA 网页。

### 逐月、季节和年际海温变化

```sh
moon run cmd/series --target js -- --kind=sst-trend --detail reference.csv study.csv
```

使用[逐日海温](#用逐日海温识别海洋热浪)的两个 CSV。先减去同一 30 年基准的逐日气候均值，再算月平均异常。每个月至少应有当月日数的 80% 有效观测。季和年分别要求 3 个、12 个有效月份，各月等权。季节按 DJF、MAM、JJA、SON 排列，DJF 的 12 月取自上年。首个研究年缺少此前的 12 月时，该季留空。

`sst_year` 按 UTC 自然年输出逐月可用天数、月异常、季异常和年异常（°C）。热浪及冷事件天数按实际日期分摊，仅对全年无缺测的年份计入趋势。各指标的 `per_decade` 为对实际年份作最小二乘拟合后乘以 10 的斜率，单位为 °C/十年或天/十年。缺年不补零，少于 3 个有效年份时仅给出均值和覆盖范围。斜率描述选定时段，不检验统计显著性，也不用于推算未来变化。

### 从浮标波谱复算波高和周期

```sh
moon run cmd/series --target js --release -- --kind=wave-spectrum --detail station.txt
```

使用解压后的 [NDBC 非方向波谱](https://www.ndbc.noaa.gov/data_spec.shtml)，首行须为 `#YY MM DD hh mm` 和 [WPM 的 47 个中心频率](https://www.ndbc.noaa.gov/faq/wavespectra.shtml)（Hz）。密度单位为 m²/Hz。按 UTC 递增排列，单次最多 50,000 条并受 8 MiB 文件上限约束。忽略 0.02 Hz 噪声带。其余任一频带为缺测码 999 时，整条记录的 `metrics` 留空，保留时间。拒绝负值、乱序频带和重复时间。

按各频带实际带宽 Δf 计算谱矩 mₙ = Σ fⁿ S(f) Δf。输出[谱有效波高](https://www.ndbc.noaa.gov/faq/wavecalc.shtml) Hm0 = 4√m₀、平均周期 Tm01 = m₀/m₁、过零周期估计 Tm02 = √(m₀/m₂)。波高单位为米，周期为秒。全零谱的波高为零，周期留空。摘要对完整记录等权平均。

`peaks_hz` 保留所有并列最高谱密度的中心频率。仅在峰值唯一时输出 `peak_hz` 和峰值周期 `tp_s`。公开谱常已舍入，不能从并列峰中还原舍入前的主峰。[示例数据](https://www.ndbc.noaa.gov/data/historical/swden/44013w2024.txt.gz)解压后可直接运行。

用 44013 站 2024 年的 17,424 条波谱按 UTC 时间匹配同站气象表，Hm0 与表中有效波高的平均绝对差为 0.00404 m。1,702 条波谱有并列最高峰，未强行选取一个周期。其余记录中有 15,523 条可与表中主峰周期配对，平均绝对差为 0.00190 s。Tm02 与表中平均周期的平均绝对差为 0.100 s，最大为 4.60 s，两者不宜直接互换。

### 逐小时余水位和最大变化

```sh
moon run cmd/series --target js -- --kind=tides --detail observed.json forecast.json
```

[余水位](../series/tides.mbt)按实测水位减预报水位计算（米）。`official_residual_m` 使用 CO-OPS 预报，`model_residual_m` 使用预报窗前的实测数据拟合的七分潮模型。正值表示实测偏高，与原有 `bias_m` 的符号约定相反。两组结果均只使用预报时段内通过质量检查的整点实测，缺测时逐时结果留空。

摘要的 `residual` 给出有效和缺测小时数，以及两组余水位各自的均值、总体标准差、最小值和最大值及其 UTC 时间。`hourly_pairs` 只计相隔一小时的连续有效点对。`max_hourly_change` 给出绝对变化最大的一对及其带符号差值（后减前），无相邻有效点时留空。极值和最大变化遇并列取最早时间，容差为 10⁻¹² 米。余水位也可能包含模型误差和测量误差，不能单独用于判定风暴增水。

以 2024 年 3 月 1–7 日的 CO-OPS 站 1612340、8518750、8724580 和 9447130 为例，672 个站点小时中有 651 个有效、21 个缺测。连续有效点对共 636 对。用预报窗之前的数据独立拟合七分潮，逐时核对两种余水位及汇总值，命令行与浏览器模块输出一致。

### 海上风能和波浪能

无需下载文件即可运行[双频带实验](../cmd/offshore/main.mbt)。

```sh
moon run cmd/offshore
moon run cmd/offshore -- --wind=20 --depth=50 --share=0.25
```

合成波谱的有效波高固定为 2 米。`--share` 给出 10 秒周期频带的方差占比（默认 0.75），余量放在 5 秒频带。默认水深 50 米时，深水近似能流约 17.16 kW/m，有限水深计算约 18.56 kW/m。调整两种周期的占比，即使波高相同，能流也会改变。风速由 10 增至 20 m/s 时，风功率密度增至 8 倍。

使用实测记录时，运行以下命令。

```sh
moon run cmd/series --target js -- --kind=wind-power --detail 44013h2024.txt
moon run cmd/series --target js -- --kind=wave-power --detail 44013w2024.txt
```

解压 NDBC [标准气象表](https://www.ndbc.noaa.gov/data/historical/stdmet/44013h2024.txt.gz)和[非方向波谱](https://www.ndbc.noaa.gov/data/historical/swden/44013w2024.txt.gz)后分别运行。也可从[浏览器模块](browser.md#在浏览器本地计算)调用 `analyzeSeries`，使用同名的 `series` 选项和单个文件。首行给出单位、记录数、有效数、有效值等权平均、峰值及首次峰值 UTC 时刻。明细对缺测保留时间和空值。

- [风功率密度](../series/energy.mbt)以气象表 WSPD 列的观测高度为准，逐条用 [ρU³/2](https://www.energy.gov/sites/prod/files/2015/05/f22/Enabling%20Wind%20Power%20Nationwide_18MAY2015_FINAL.pdf) 计算，单位 W/m²，缺测码 99。默认空气密度 1.225 kg/m³。没有做轮毂高度订正，也没有使用风机功率曲线。
- 波谱逐频带累加 ρg S(f) Δf Cg，得[单位波峰长度的能流](https://repository.library.noaa.gov/view/noaa/9709/noaa_9709_DS1.pdf)，单位 W/m。海水密度 1,025 kg/m³。文件命令使用深水群速 g/(4πf)，与[波谱计算](#从浮标波谱复算波高和周期)共用带宽和缺测规则。MoonBit 函数 `wave_power(spectrum, depth_m=20)` 可用有限水深线性色散关系求各带群速。输入为 47 个可缺测的谱密度值，噪声带不参与。没有计入方向投影、破碎或装置转换损失。

在 44013 站 2024 年样本中，52,665 条气象记录有 52,640 个有效风速，平均功率密度约 205.29 W/m²。17,424 条波谱的平均深水能流约 4.736 kW/m。逐条与独立风速计算、谱有效波高和能量周期法对照，最大绝对差分别小于 10⁻¹¹ W/m² 和 2 × 10⁻¹⁰ W/m。该比较验证公式，未检验站点是否满足深水条件。两个指标单位不同，均不表示可发电量。

## 逐项重算

[佛罗里达群岛海温](sst-replay.md)将 NOAA 的两列分别建立基准。`SST@90th_HS` 指 HotSpot 第 90 百分位所在像元的海温。工作台使用这一列，`SST_MIN` 另由命令行复算。

[波谱、潮位、海冰、海平面和热含量](../scripts/verify_series.md)给出原始序列的出处、版本、摘要、计算方法与失败条件。只比较 2005–2025 共同年份时，0–700 m 和 0–2,000 m 的年热含量斜率约为 7.0212、10.8345 ZJ/年，差值约为 3.8133 ZJ/年。两个深度范围重叠，不能把各自的不确定度直接相加。
