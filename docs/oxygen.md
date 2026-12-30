# 溶解氧、饱和度与低氧筛查

[返回模块地图](../README.md#模块地图)

```sh
moon run cmd/oxygen
moon run cmd/oxygen -- --water=35,15,1025 --oxygen=50
moon run cmd/oxygen -- --level=35,35.16504,6,1200 --oxygen=1.8 --unit=mg/L --threshold=2
```

这些示例均为合成数据。第一条命令与第二条等价。实用盐度 35、位温 15 °C、原位密度 1,025 kg/m³ 时，平衡浓度约为 247.78 μmol/kg。输入 50 μmol/kg，得到 1.640 mg/L、20.18% 饱和度和 197.78 μmol/kg 表观耗氧量。

## 从 BGC-Argo 剖面识别低氧层

在[在线工作台](https://castiel-io.github.io/open-ocean-science-platform/)打开「生态环境 → 溶解氧与低氧」，在「水样来源」选择「实测氧 · 阿拉伯海」。[内置示例与本地文件导入](../browser/platform/README.md#实测溶解氧)均使用下文的质控与分段规则。网页还可导入部分 NetCDF-4 文件。

准备 Node.js 24 和[两份 GSW-C 数表](argo.md#从温盐压观测计算海水性质)，下载[阿拉伯海 5905091 第 1 周期](https://data-argo.ifremer.fr/dac/aoml/5905091/profiles/SD5905091_001.nc)。在仓库根目录运行以下命令。第二条会列出每个有效水样，并把最大相邻深度间隔收紧到 20 米。

```sh
moon run cmd/bgc --target js --release -- --atlas GSW-C SD5905091_001.nc
moon run cmd/bgc --target js --release -- --atlas GSW-C --levels --threshold=2 --gap=20 SD5905091_001.nc
```

[读取器](../argo/oxygen.mbt)接收单剖面的 Argo synthetic profile 1.0 文件（CDF-1 或 CDF-2，至多 16 MiB、10,000 个层位）。这里的 synthetic 指数据中心把不同采样序列对齐到共同压力轴。氧浓度取自浮标观测。多周期合集、NetCDF-4/HDF5 和实时模式文件不在此命令的支持范围内。

- 按 [Argo 参数模式说明](https://argo.ucsd.edu/data/how-to-use-argo-files/)逐项匹配参数名，PRES、TEMP、PSAL、DOXY 均须为 D。仅读取调整值，不用原始值补洞。位置 QC 须为 1，时间 QC 可为 1 或 8。
- 压力和氧的调整 QC 须为 1，氧的压力偏移须为零。温盐另接受[数据中心插值的 QC 8](https://www.go-bgc.org/data/data-faq)，逐层保留这两个质量码。调整误差须非负且小于填充值。氧的筛查范围为 0–600 μmol/kg，负值直接剔除。
- 原始氧、调整氧、两套质量码、调整误差和压力偏移均为空时，该层计入 `unsampled`。有测氧记录但未通过检查的层计入 `rejected`，给出原层号和首个失败原因。每个有效层用同层温盐压、经纬度和数表求绝对盐度、原位密度和深度，再换算氧浓度、饱和度与表观耗氧量。

[低氧层计算](../oxygen/layers.mbt)在被剔除的测氧层和超过 `--gap` 的间隔处分段。默认间隔上限 60 米，属于可调的分析选择。氧采样之间仅有温盐的层位不单独切断序列。每个连续段给出首末样本和最低浓度样本。低于阈值的相邻样本组成一层，边界按两侧观测的 mg/L 随深度线性插值。缺一侧观测时，该边界和厚度均为 `null`。层界是估计值，未传播传感器误差，不能据单条剖面推断持续时间或整个海区的低氧范围。

输出为一个 JSON 对象。浮标、周期、方向和剖面号标识本次观测，`index` 为文件中从零开始的原层号。`coverage: []` 表示无有效测氧数据。某段的 `layers: []` 表示该段有效样本中未见低氧。`--levels` 可展开逐层输入和计算结果。

### 跃层与最低氧的相对位置

[逐段计算](../oxygen/structure.mbt)只比较同一连续测氧段中的相邻有效样本。用 [TEOS-10 保守温度 CT](https://www.teos-10.org/pubs/gsw/html/gsw_CT_from_t.html) 和[以海面为参考的位密度异常 σ₀](https://www.teos-10.org/pubs/gsw/html/gsw_sigma0.html) 计算梯度。深度向下为正，Δz 为两次采样的深度差。

| 输出 | 候选区间的选择 | 梯度单位 |
|---|---|---|
| `coverage[].thermocline` | (浅层 CT − 深层 CT) / Δz 最大的正值 | °C/m |
| `coverage[].pycnocline` | (深层 σ₀ − 浅层 σ₀) / Δz 最大的正值 | kg/m⁴ |

每段各取一个峰值，并列时取较浅的一对。只有单点或该方向没有正梯度时，相应字段为 `null`。原层号 `upper_index`、`lower_index` 对应采样深度 `top_m`、`bottom_m`。区间中点 `mid_m` 处的 `oxygen_mg_l` 取两端浓度的均值，严格低于阈值才标为 `hypoxic`。段内最低氧采样深度减去中点得到 `minimum_offset_m`，正值表示最低氧样本更深。加 `--levels` 可查各层的 `ct_c`、`sigma0_kg_m3` 和温盐质量码。库调用可用 [paired_level](../oxygen/oxygen.mbt) 构造配对数据，向 `structure` 传入 `PairedSample` 序列，质控剔除位置传入 `None`。

**阿拉伯海 5905091** 的两个峰值都出现在原层 76 和 79 之间，深度为 92.85–96.03 米。该区间内的估计低氧上界为 95.94 米。最低氧样本位于 169.51 米，比区间中点深 75.07 米。两端温盐 QC 均为 8。**南大西洋 5905142** 的最强降温和增密区间中点分别为 441.50 和 63.88 米，且观测中未见低氧。

这里采用[最大梯度法](https://os.copernicus.org/articles/19/887/2023/)的局部差分思路，未平滑或限定季节和深度范围。相邻测氧点之间可能有更密的温盐采样。峰值受采样间距、插值和噪声影响，区间宽度只反映采样间距，不能据此确定跃层厚度、常年位置或低氧成因。

### 叶绿素与垂向生态结构

在「水样来源」选择「叶绿素与氧 · 墨西哥湾」。也可下载 [4903622 第 30 周期](https://data-argo.ifremer.fr/dac/aoml/4903622/profiles/SD4903622_030.nc) 用 Node.js 24 将工作台支持的 NetCDF-4 字段写入一个新的经典格式文件，再用上文的数表计算。CDF-1/2 原件可直接用于第二条命令。

```sh
node browser/platform/argo-classic.mjs SD4903622_030.nc gulf.cdf
moon run cmd/bgc --target js --release -- --atlas GSW-C --levels gulf.cdf
```

- [读取器](../argo/oxygen.mbt)按名称独立检查 CHLA 模式。仅使用 D 模式、调整 QC 1、非负且有有效调整误差的 `CHLA_ADJUSTED`，单位 mg/m³。仅将 `CHLA_dPRES` 和 `DOXY_dPRES` 同为零且原层号相同的有效样本配对。原始值不补缺，负值不置零。此严格筛选会缩小近零浓度和错位采样时的有效范围。
- [ecology](../oxygen/ecology.mbt) 遇任一变量被剔除或相邻配对深度差超过 `--gap` 即分段。中间没有尝试采样的层位可跳过。每段取叶绿素最大观测值，并列取较浅者。`edge` 表示所选点在段边缘。按实际深度梯形积分得到 `integral_mg_m2`，单点为 `null`。不向海面或海床外推。
- 在同一段内用相邻配对层重算温跃层、密跃层候选和低氧界面。峰值深度减去候选中点或低氧上界得到偏移，正值表示峰值更深。只有一层低氧且上界已知时才报告对应偏移。峰值处氧浓度为同层观测换算值。
- 单份文件结果中，`chlorophyll` 保存模式、配对统计与剔除原因，`--levels` 展开 `samples`（原层号、调整值、调整误差）。`ecology` 给出各段结构及峰值。无 CHLA 或非 D 模式时 `ecology` 为 `null`，已检查但没有配对时为 `[]`。网页导出的 `oxygenProfile` 还保留完整测氧结果。双文件模式分别保存两期信息，跨周期差值仍针对氧与温密结构。

**墨西哥湾，2022 年 8 月 1 日**　默认设置下，69 个测氧层中有 43 个配对层。最大值所在段从 7.96 到 150.86 米，共 25 层，段内积分为 23.18 mg/m²。最大值 0.611 mg/m³，文件给出的调整误差为 0.070 mg/m³。峰值在 76.46 米，氧浓度为 5.102 mg/L，比温跃层和密跃层候选中点均深 32.35 米。该段未见低于 2 mg/L 的样本。按 [Argo 对荧光与叶绿素的说明](https://argo.ucsd.edu/data/data-faq/)，荧光换算受光照和细胞性质等因素影响。单次观测最大值不能确定生物量峰值或藻华，积分未传播误差。

用 8 份 SD 文件、4 组（最大间隔 m，阈值 mg/L）设置 (60, 2)、(5, 2)、(60, 5)、(60, 4.2) 复核。7 份 NetCDF-4 使用同一[字段转换](../browser/platform/argo-classic.mjs)，另 1 份为经典格式。转换后独立筛选得到 690 个配对层，另用 GSW-C 复算物性、按各层代表厚度求和。段内积分最大绝对差小于 10⁻¹² mg/m²。此项比较计算一致性，不覆盖独立解码 NetCDF-4。

### 最低氧处有没有同压硝酸盐

先从全部通过筛查的氧样本中找最低读数，再查该压力有没有硝酸盐。若先筛出两项都有值的层，可能会错过最低氧。下表列出两台浮标第 1 周期的上浮剖面，压力和浓度均为调整值。

| 浮标 / Float | [Argo GDAC](https://doi.org/10.17882/42182) | 深度 / Depth (m) | 海压 / Pressure (dbar) | O₂ (mg/L) | 同压硝酸盐 / Nitrate at the same pressure (μmol/kg) |
|---|---|---:|---:|---:|---:|
| 5904655 | [BD](https://data-argo.ifremer.fr/dac/aoml/5904655/profiles/BD5904655_001.nc) · [D](https://data-argo.ifremer.fr/dac/aoml/5904655/profiles/D5904655_001.nc) · [SD](https://data-argo.ifremer.fr/dac/aoml/5904655/profiles/SD5904655_001.nc) | 645.83 | 650.93 | 0.892 | 40.314 |
| 1902489 | [BD](https://data-argo.ifremer.fr/dac/aoml/1902489/profiles/BD1902489_001.nc) · [D](https://data-argo.ifremer.fr/dac/aoml/1902489/profiles/D1902489_001.nc) · [SD](https://data-argo.ifremer.fr/dac/aoml/1902489/profiles/SD1902489_001.nc) | 383.37 | 385.85 | 0.210 | 缺测 / Unsampled |

在生化文件 BD 和温盐压文件 D 中核对采样组与原始 `PRES`，用未舍入的压力精确配对。在合成文件 SD 中，另查两项的调整质量码和[压力偏移](https://doi.org/10.13155/55637) `DOXY_dPRES`、`NITRATE_dPRES`。

- **5904655** 的 62 个有效测氧层中，最低氧处两项同组同层（原始压力 650.90 dbar），调整 QC 均为 1，偏移均为零。该层温盐经过插值。硝酸盐报告的调整误差为 1.292 μmol/kg，校准备注提到氧传感器故障，未注明发生时间。这里只确认采样和报告值，无法据此确定仪器精度或连续水体中最低氧的确切深度。
- **1902489** 的 502 个有效测氧层中，最低氧处没有同压硝酸盐，保留缺测。SD 中两项调整 QC 均为 1 的 77 行里，50 行插值了硝酸盐，7 行插值了氧，仅 20 行是同压实测，最浅也在 991.67 米。

### Nitrate at the oxygen minimum

Find the lowest accepted oxygen reading **before** looking for nitrate. The [table](#最低氧处有没有同压硝酸盐) gives adjusted pressures and concentrations for two cycle 1 ascents. Check sampling groups and match unrounded raw `PRES` in the biogeochemical (BD) and core (D) files. In the [synthetic profile](https://doi.org/10.13155/55637) (SD), also check adjusted QC and both pressure offsets, `DOXY_dPRES` and `NITRATE_dPRES`.

- **5904655** recorded nitrate at the lowest of 62 accepted oxygen readings. Both sensors sampled the same level in the same group at a raw pressure of 650.90 dbar. Both adjusted QC flags are 1 and both offsets are zero. Temperature and salinity were interpolated. The reported nitrate adjustment error is 1.292 μmol/kg. The calibration note mentions an undated oxygen sensor failure. These records establish sampling, but cannot establish sensor accuracy or the exact depth of the minimum between samples.
- **1902489** had no nitrate sample at the lowest of 502 accepted oxygen readings. Leave nitrate missing there. Of the 77 SD rows with both adjusted QC flags equal to 1, 50 contain interpolated nitrate and seven contain interpolated oxygen. The shallowest of the 20 direct pairs was at 991.67 m.

#### 复算示例 / Reproduce

在源码根目录准备 MoonBit 1.0.0-rc3、Node.js 24、[两份 GSW-C 数表](argo.md#从温盐压观测计算海水性质)和表中的文件。使用新的输出文件名。前 3 行把浮标号换成 1902489 可复查另一条剖面的最低氧。

From the source root, use MoonBit 1.0.0-rc3, Node.js 24, the [two GSW-C headers](argo.md#从温盐压观测计算海水性质) in `GSW-C` and the files in the table. Use fresh output names. Replace 5904655 with 1902489 in the first three lines to check the other minimum.

```sh
node browser/platform/argo-classic.mjs SD5904655_001.nc oxygen-5904655.cdf
moon run cmd/bgc --target js --release --frozen -- --atlas GSW-C --levels oxygen-5904655.cdf > oxygen-5904655.json
node -p "require('./oxygen-5904655.json').levels.sort((a,b) => a.oxygen_mg_l - b.oxygen_mg_l)[0]"
moon run cmd/cf --target js --release --frozen -- BD5904655_001.nc --variable=NITRATE_ADJUSTED > nitrate-5904655.json
node -p "require('./nitrate-5904655.json').values[1 * 492 + 51]"
moon run cmd/cf --target js --release --frozen -- BD1902489_001.nc --variable=PRES > pressure-1902489.json
node -p "const p = require('./pressure-1902489.json').values; p.slice(511).includes(p[192])"
```

索引从 0 起。5904655 的 SD 原层 376 对应 BD 第 1 组第 51 层，数组形状为 `[2, 492]`，读得 40.314 μmol/kg。1902489 的 SD 原层 200 对应 BD 第 0 组第 192 层，原始压力为 386 dbar。硝酸盐组从位置 511 开始，查找结果为 `false`。这些索引只适用于所列文件版本。`cmd/bgc` 定位氧样本，`cmd/cf` 只读数值。采样组、质量码、偏移和校准信息须另查原件。

Indices start at zero. For 5904655, SD index 376 maps to BD group 1, level 51 in an array of shape `[2, 492]`, yielding 40.314 μmol/kg. For 1902489, SD index 200 maps to BD group 0, level 192 at a raw pressure of 386 dbar. The nitrate group starts at offset 511 and the lookup returns `false`. These indices are file-specific. `cmd/bgc` locates oxygen samples and `cmd/cf` reads numeric values. Verify groups, flags, offsets and calibration notes separately in the originals. [Argo 数据署名 / Data credit](argo-ph.md#data-credit)

### 同一浮标跨周期比较

在工作台「水样来源」选「跨周期 · 阿拉伯海」。命令行使用前文的第 1 周期文件和 [5905091 第 2 周期](https://data-argo.ifremer.fr/dac/aoml/5905091/profiles/SD5905091_002.nc)。

```sh
moon run cmd/bgc --target js --release -- --atlas GSW-C --levels --compare SD5905091_002.nc SD5905091_001.nc
```

[compare_cycles](../oxygen/cycles.mbt) 要求同一浮标、同一升降方向、周期不同且周期号和时间顺序一致。文件可反序选择。两期使用同一个氧阈值和最大测氧间隔。所有差值均为后期减前期，深度变化为正表示加深。站距按半径 6,371 千米的球面大圆距离计算。

1. 两期各自质控、分段。求两组连续深度区间的交集，只保留有厚度的部分。若只有孤立点或两期不相交，`spans` 为空，平均差为 `null`。
2. 每个共同段合并双方采样深度，在一侧缺少同深度点时，用本段内夹住该深度的两个样本线性插值，分别对齐氧浓度、CT 和 σ₀。逐段对氧浓度差做梯形积分，以总共同厚度为分母计算 `mean_delta_mg_l`。不按层数加权。
3. 逐段重算最低氧、阈值交点与低氧层。最低氧可落在裁切后的插值端点。温跃层和密跃层候选只用完全落在共同段内的相邻原始配对层，避免插值引入细小间距。仅当各有一层低氧且相应边界已知时计算该边界的位移，厚度变化要求两期都闭合。若有多层，不自动配对。

命令行输出和网页导出的 `oxygenCycles` 都包含 `earlier`、`later` 两个原剖面结果以及 `comparison`。加 `--levels` 可展开每段 `rows`。其中 `upper` 和 `lower` 是该期原始层号，相同表示命中原层。共同段的最低氧与低氧样本 `index` 从零起指向本段 `rows`，温密候选的层号仍指向各自原文件。`delta` 给出段内变化，网页表格选最长共同段，同长取较浅段。

**阿拉伯海示例**　2017 年 3 月 5 日与 10 日相隔 4.96 天，站距 22.18 千米。在默认设置下，两个周期各 208 个有效层，约 6.68–1,976.98 米共同范围内有 414 个对齐深度，深度加权平均氧浓度变化为 −0.0494 mg/L。低氧层上界加深 7.08 米，下界加深 72.29 米，厚度增加 65.21 米。温跃层与密跃层候选中点分别加深 12.35 和 7.64 米。浮标随水体移动，空间差异、采样与测量误差都可能影响结果，两次观测不能确定长期脱氧趋势。

独立读取第 1、2、[3](https://data-argo.ifremer.fr/dac/aoml/5905091/profiles/SD5905091_003.nc)、[10](https://data-argo.ifremer.fr/dac/aoml/5905091/profiles/SD5905091_010.nc) 周期，用 GSW-C 复算水体性质。六种配对各取四组（最大间隔 m，阈值 mg/L）设置，即 (60, 2)、(20, 2)、(5, 2)、(60, 1)。合计核对 7,721 个对齐深度。分别按各期原采样区间做中点积分，[公开复算](bgc-replay.md)得到的平均氧变化最大绝对差约为 9.1 × 10⁻¹⁵ mg/L。此项衡量计算一致性。

### 实测复算

下表采用 2 mg/L 阈值和 60 米间隔上限，均为第 1 周期。数据来自 [Argo GDAC](https://doi.org/10.17882/42182)，文件可能随延时质控更新。

| 浮标 | 有效测氧层数 | 结果 |
|---|---:|---|
| [5905091](https://data-argo.ifremer.fr/dac/aoml/5905091/profiles/SD5905091_001.nc) | 208 | 低氧层约 95.9–1,498.3 米，厚约 1,402.4 米 |
| [5905142](https://data-argo.ifremer.fr/dac/aoml/5905142/profiles/SD5905142_001.nc) | 208 | 6.3–1,973.1 米内最低为 5.81 mg/L，未见低氧 |
| [5904106](https://data-argo.ifremer.fr/dac/aoml/5904106/profiles/SD5904106_001.nc) | 290 | 上界约 402.2 米，最深样本 1,974.5 米仍低氧，下界和厚度未知 |
| [5904851](https://data-argo.ifremer.fr/dac/aoml/5904851/profiles/SD5904851_001.nc) | 206 | 原层号 21、29 缺少有效调整氧，分为三段 |

对 5905091 运行上面的第二条命令，原层号 674 与下一个测氧样本之间的深度间隔超过 20 米。此时仍能估计上界，但无法确认下界和厚度。比较不同剖面时应同时报告阈值和允许的最大间隔。

另核对 5902265、5904600、5904770、5904853、5905068、5905092 和 5906019。11 份文件中有两份无有效测氧数据。独立读取文件并用 GSW-C 换算其余 1,814 个水样，氧浓度最大绝对差小于 6 × 10⁻¹⁵ mg/L。用这些结果独立插值，已闭合低氧层的厚度最大绝对差小于 2 × 10⁻¹⁰ 米。差值衡量计算一致性，不代表实测精度。

对上述 11 份文件重新读取原始记录，以 GSW-C 独立计算 CT 和 σ₀，在 60 米间隔下分别用 1、2、6 mg/L 阈值，另用 20 米间隔和 2 mg/L 阈值复算。四组中候选端点原层号、缺失状态和中点低氧标记均一致。温度和密度梯度最大绝对差分别小于 8.1 × 10⁻¹⁵ °C/m 和 9.5 × 10⁻¹⁴ kg/m⁴。收紧间隔后出现的 189 个单点段均无跃层候选。

## 输入与计算

使用自定义水样时必须提供氧观测 `--oxygen`。单位默认为 `umol/kg`，也可用 `--unit=mg/L`。两种水样参数互斥。

| 选项 | 按顺序输入 | MoonBit 接口 |
|---|---|---|
| `--water` | 实用盐度 SP、以 0 dbar 为参考的 ITS-90 位温（°C）、原位密度（kg/m³） | [diagnose](../oxygen/oxygen.mbt) |
| `--level` | SP、绝对盐度 SA（g/kg）、ITS-90 原位温度（°C）、海压（dbar） | [at_level](../oxygen/oxygen.mbt) |

`at_level` 用[海水物性模块](../seawater/temperature.mbt)求位温和保守温度，再计算[原位密度](../seawater/state.mbt)。两种盐度须来自同一水样，程序不校验两者在地理位置上的一致性。只有温盐资料时，可直接调用 `solubility(sp, pt0_c)` 求平衡浓度。实际溶解氧须由观测给出。

- `equilibrium_umol_kg` 按 [Garcia 与 Gordon 溶解度拟合及 GSW 说明](https://www.teos-10.org/pubs/gsw/html/gsw_O2sol_SP_pt.html)计算，取含饱和水汽的空气、绝对气压 101,325 Pa 和零海压。深层水样也以位温对应的海面平衡浓度为参照。
- `saturation_pct` 为观测浓度除以平衡浓度再乘 100。`aou_umol_kg` 为平衡浓度减去观测浓度，过饱和时为负值。表观耗氧量受混合和初始饱和度影响，不能单独给出生物耗氧速率。
- `oxygen_mg_l` 将 μmol/kg 乘以 0.0319988 mg/μmol 和原位密度（kg/L）得到。`hypoxic` 仅在浓度严格低于 `--threshold` 时为真。默认采用 [NOAA 常用的 2 mg/L 筛查值](https://coastalscience.noaa.gov/crp/hypoxia/)，不代替特定物种、海区或持续时间的判据。

计算范围为 SP 0–40、位温 −2 至 40 °C、原位密度 950–1,100 kg/m³、氧浓度 0–1,000 μmol/kg，阈值大于 0 且不超过 20 mg/L。使用 `--level` 还须满足海水物性模块的范围。超界或非有限输入返回 `None`，命令以失败状态退出。输入前需自行剔除缺测码、核实单位与质控标记。

## 数值复核

对 169 个盐度与位温组合，用 GSW-C 的 `gsw_o2sol_sp_pt` 逐点核对，平衡浓度最大绝对差小于 3.5 × 10⁻¹³ μmol/kg。再取[南太平洋](argo-5900400.csv)和[北大西洋](argo-6902746.csv)两条浮标剖面共 164 层，独立调用 GSW-C 计算位温、密度及溶解度。配入合成氧观测后，平衡浓度和表观耗氧量的最大绝对差均小于 4.6 × 10⁻¹³ μmol/kg。该复核验证公式与单位转换，不表示浮标实测到了低氧。
