# 溶解氧、饱和度与低氧筛查

[返回模块地图](../README.md#模块地图)

```sh
moon run cmd/oxygen
moon run cmd/oxygen -- --water=35,15,1025 --oxygen=50
moon run cmd/oxygen -- --level=35,35.16504,6,1200 --oxygen=1.8 --unit=mg/L --threshold=2
```

这些示例均为合成数据。第一条命令与第二条等价。实用盐度 35、位温 15 °C、原位密度 1,025 kg/m³ 时，平衡浓度约为 247.78 μmol/kg。输入 50 μmol/kg，得到 1.640 mg/L、20.18% 饱和度和 197.78 μmol/kg 表观耗氧量。

## 从 BGC-Argo 剖面识别低氧层

在[在线工作台](https://castiel-io.github.io/open-ocean-science-platform/)打开「生态环境 → 溶解氧与低氧」，在「水样来源」选择「实测氧 · 阿拉伯海」。[四个内置示例与本地文件导入](../browser/platform/README.md#实测溶解氧)均使用下文的质控与分段规则。网页还可导入部分 NetCDF-4 文件。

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
