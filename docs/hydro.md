# 水文断面与海洋动力

[返回模块地图](../README.md#模块地图)

从仓库根目录运行命令。先准备 [Argo 观测和 GSW-C 图集](argo.md#从温盐压观测计算海水性质)。文件顺序决定断面方向，指定海压时用 dbar，指定水深时用米。

## 自选水层与相对地转流

```sh
moon run cmd/hydro --target js -- --atlas GSW-C --window=20,150,15,0.075 first.nc later.nc
moon run cmd/hydro --target js -- --atlas GSW-C --flow=700,10,50,100,300,700 station-a.nc station-b.nc
```

[水柱诊断](../hydro/budget.mbt)用 `--window` 指定积分上下界、混合层参考深度（均为米）及 σ₀ 增量（kg/m³），默认值为 `10,700,10,0.03`。`budget` 按剖面给出相对 0 °C 保守温度的热含量（J/m²）和混合层深度，`budget_change` 比较同浮标同方向的主剖面。覆盖不足或跨缺口时保留空值。

[相对地转流](../hydro/flow.mbt)用 `--flow` 指定参考海压和 1–64 个目标海压（dbar）。按文件顺序从 A 指向 B，`left_relative_m_s` 表示相对参考层、垂直于连线的速度分量，向左为正。参考层的零值只定义相对基准。沿线分量和绝对流速均未知。

程序限用两个不同浮标的主剖面，定位和时间 QC 均为 1，同半球、绝对纬度至少 5° 且不在极点，相距 1–500 km、时间相差不超过 24 小时。两站都须连续覆盖所求压力区间。依照 [TEOS-10 动力高度](https://www.teos-10.org/pubs/gsw/html/gsw_geo_strf_dyn_height.html)和[地转流关系](https://www.teos-10.org/pubs/gsw/html/gsw_geostrophic_velocity.html)，在观测层间线性插值标准比容异常，用梯形法积分。层距、采样时间差与参考层选择都会影响结果。

浏览器从 `browser/hydro.mjs` 导入 `analyzeHydro`，传入 `{files, atlas, window, flow}`。两个可选参数与命令行使用相同的逗号分隔字符串。Worker 的消息格式为 `{id, hydro: {files, atlas, window, flow}}`。

### 估算断面相对地转输运

```sh
moon run cmd/hydro --target js -- --atlas GSW-C --transport=700,10,50,100,300,700 a.nc b.nc c.nc
```

首个数为参考海压，随后 2–64 个递增海压给出积分分层边界（dbar）。沿输入顺序依次连接 2–32 个不同浮标的主剖面。每段向左为正，向右为负。参考面上的相对速度为零，真实的参考层流速未知。故 `left_relative_sv` 是相对体积输运（1 Sv = 10⁶ m³/s），不含参考面上的背景流。

每个 `transport_leg` 沿用两站地转流的距离、时间、纬度和观测连续性限制。以两站实测海压、分层边界和参考面合并得到共同等压面，按两站对应深度的平均值计算层厚，以相邻等压面法向速度的均值乘层厚和站距，再逐层累加。缺口与参考面隔开的层留空，保留其余有效层。任一段不完整、重复浮标或整条断面采样跨度超过 24 小时，`transport_summary` 的总输运留空。请按实际断面方向排列文件，避免折返或自交。

### 内波频率范围与垂向模态

```sh
moon run cmd/hydro --target js -- --atlas GSW-C --modes=200,400,3 D5900400_001.nc
```

输入上下边界深度（米）和模态数量（1–8）。每条主剖面的 `internal_waves` 采用相邻原始层的 [TEOS-10 浮力频率平方](https://www.teos-10.org/pubs/gsw/html/gsw_Nsquared.html)。在传统旋转、线性分层模型下，仅考虑 N > |f| 时的超惯性波，局地传播的[角频率范围](https://tos.org/oceanography/assets/docs/18-4_robertson.pdf#page=3)为 |f| < ω < N。全窗口共有范围的两端见 `common_lower_rad_s` 和 `common_upper_rad_s`，无交集则为空。该范围不代表实测波谱。

[模态求解](../modes/vertical.mbt)采用[静水、Boussinesq 刚盖近似](https://doi.org/10.1175/JPO-D-14-0002.1)，各层 N² 取常数，界面处位移和导数连续。窗口两端位移为零，逐阶给出长波特征速度（m/s）和 65 个等距的相对位移，最大采样绝对值归一为 1。窗口边界由用户指定，不能直接解释为全水深模态。采样不足可能影响高阶解。缺测、跨层超过 100 米或 N² 非正时不补值，模态为空。厚度小于 1 微米或正的 N² 超出 10⁻¹⁴–1 s⁻² 时，求解器返回 `unresolved`。

### 沿观测站提取垂直断面

```sh
moon run cmd/hydro --target js -- --atlas GSW-C --section=10,50,100,200,700 a.nc b.nc c.nc
```

`--section` 接受 1–64 个严格递增的深度（0–12,000 米）。浏览器的 `analyzeHydro` 可传 `section: "10,50,100,200,700"`，Worker 沿用 `hydro` 请求。按输入顺序读取 2–32 个文件各自的首条主剖面，依次追加 `section_station`。站号从 0 开始，`distance_km` 是累计球面距离，`leg_km` 和 `time_offset_h` 是相对前站的距离和有符号时差。不同时间采集的剖面可并列对照，`link` 标明邻站是否适合进一步比较。

`levels` 给出每个深度的绝对盐度、保守温度、原位密度、位密度异常和声速。每项保留原始层号及取值方式。只在相邻原始层、间距不超过 100 米时作垂直线性插值。缺口、范围外和整站无合格层分别标为 `gap`、`outside`、`no_data`，数值为空。默认不做站间插值。若所有站都没有可用剖面，整批返回错误。

### 估算两站之间的剖面

```sh
moon run cmd/hydro --target js -- --atlas GSW-C --section=10,50,200 --between=ct,200,0.25,0.5,0.75 --sigma=0.1,0.2 a.nc b.nc
```

`--between` 依次指定变量、允许的最大站距（1–500 km）和沿每段的 1–16 个递增比例（不含 0 和 1）。变量可选保守温度 `ct`（°C）、绝对盐度 `sa`（g/kg）、原位密度 `rho` 或位密度异常 `sigma0`（kg/m³）、声速 `speed`（m/s）。先按 `--section` 取值，再按站距比例线性插值。`section_between` 每条对应一个站间位置。只用 `link=local` 的相邻站，超出自定站距、任一侧缺测时，估计与不确定度均留空。

`--sigma` 按文件顺序给每站一个标准不确定度，适用于该站所有目标深度，单位与变量一致。示例数值为假设值。若两站误差不相关，位置比例为 f，按[不确定度传播律](https://physics.nist.gov/cuu/Uncertainty/combination.html)有 u² = (1−f)²u₁² + f²u₂²。`standard_uncertainty` 仅反映给定输入误差的传播，不含时差和未解析空间变化的影响，不代表置信区间。

### 筛选相邻站之间的锋面候选

```sh
moon run cmd/hydro --target js -- --atlas GSW-C --section=10,50,200,700 --front=ct,0.005 a.nc b.nc c.nc
```

浏览器和 Worker 的 `hydro` 请求可同时传入 `section` 和 `front: "ct,0.005"`。对每个共同深度，以后一站减前一站，除以两站的球面距离（千米）。`section_gradient` 给出保守温度 `ct`（°C/km）、绝对盐度 `sa`（g/kg/km）、原位密度 `rho` 和位密度异常 `sigma0`（kg/m³/km）的有符号梯度，另列声速梯度（m/s/km）。所选量的梯度绝对值达到指定正阈值时，`candidate` 为真。示例阈值仅用于演示。

只比较不同浮标、时间质控均为 1、时差不超过 24 小时且相距 1–500 千米的相邻站。其余站对或任一侧缺测时，梯度和判定均为空。`front_summary` 按站对和深度统计可比较、不可比较及达标的格数，`strongest` 保留绝对梯度最大的可比较格，并列取首个。该结果表示站间平均变化，可能受采样时差影响，无法单独确认锋面位置。

### 定深格点客观分析

```sh
moon run cmd/hydro --target js -- --atlas GSW-C --section=10,100 --objective=ct,6,2,0.2,75,120 --domain=7,78,10,79,13,5 D6904086_001.nc D6904087_001.nc
```

`--domain` 按西、南、东、北、经度点数、纬度点数定义含端点的经纬网，西界大于东界时跨 180°。经纬各至少 2 点，所有深度合计不超过 4,096 格。`--objective` 依次为变量、常数背景、背景场标准差、观测误差标准差、相关长度与搜索半径（后两者单位为 km，各为 1–500，半径不超过 3 倍相关长度）。变量可用 `ct`（°C）、`sa`（g/kg）、`sigma0`（kg/m³）。示例参数为假设值。

[格点估计](../hydro/objective.mbt)对每个深度独立进行。按球面距离选取邻站，用球面两点弦长 d 构造高斯相关 exp(−d²/(2L²))，假设同层观测误差独立且等方差。每层输出一条 `objective_grid`，从南到北、每行从西往东。每格列出候选站号、估计和[模型条件下的场标准差](https://gaussianprocess.org/gpml/chapters/RW2.pdf) `posterior_sd`。它不含新增观测噪声，也未考虑岸线阻隔和时间演变。沿用站内插值缺口限制，时间和位置质控须为 1。有效邻站不足两处、重复浮标或近重合站位、站间时差超过 24 小时或数值病态时留空。

### 按三个端元估算水团混合比例

```sh
moon run cmd/hydro --target js -- --atlas GSW-C --mixing=33,-1,36.5,-1,35.5,15 D5900400_001.nc
```

按顺序给出三个端元各自的绝对盐度（g/kg）与保守温度（°C），示例为假设值。[三端元计算](../hydro/mixing.mbt)假定两项示踪量均按质量比例线性混合，用温盐平面中的三角形求解比例，三者之和为 1。重合、近共线或超出取值范围的端元会被拒绝。仅处理主剖面已通过质控的观测层，保留原始层号。

`water_mass` 中 `fractions` 与端元输入顺序一致，`dominant` 从 0 编号，最大比例并列时为空。`vertex`、`edge`、`inside` 分别表示顶点、边界和内部。超出三角形的点标为 `outside`，比例与主导端元留空。比例边界容差 10⁻¹⁰ 仅用于数值舍入。结果取决于给定端元，不能单独确定水团的地理来源或形成过程。

### 给定水平波长，比较内波相速和群速

```sh
moon run cmd/hydro --target js -- --atlas GSW-C --modes=200,400,3 --wavelength=5,10,50 D5900400_001.nc
```

`--wavelength` 接受 1–16 个递增的水平波长（0.01–10,000 km）。每个已求出的垂向模态增加 `dispersion`，依次给出角波数（rad/m）、角频率（rad/s）、周期（小时）、水平相速和群速（m/s）。[计算](../hydro/dispersion.mbt)在局部恒定科氏参数、无背景流的静水近似下，按[旋转浅水色散关系](https://staff.cgd.ucar.edu/islas/teaching/4_Shallow_water.pdf)取 ω² = f² + c²k²，水平相速为 ω/k，群速为 c²k/ω，c 是该模态的长波特征速度。

波长小于窗口厚度 20 倍时标记 `short_wave`，这是模型采用的保守筛选条件。角频率不在整个深度窗口共有的 |f| < ω < min(N) 内时标记 `outside_band`。两种情况下周期、频率和速度均留空。结果取决于给定的波长和层结，不代表发现了实际波列。

### 数值复核

- 用上例两站的三种物性在 0、10、100、200 米分别估计 15 × 13 个格点。交换站序复算，两次合计有 1,440 项能估计，3,240 项因邻站不足留空。与 NumPy 独立求解相比，估计值和条件标准差的最大绝对差分别小于 3 × 10⁻¹³ 和 2 × 10⁻¹⁴（各变量原单位）。
- 采用上述假设端元，7 份主剖面的 1,493 层中有 1,337 层落在三角形内，156 层在外。交换端元顺序再求解，域内比例与独立线性方程解的最大绝对差小于 1.3 × 10⁻¹⁴。
- 24 个垂向模态各检验 8 个波长。其中 138 组给出结果，54 组因波长过短留空。与角频率的五点中心差分相比，群速最大绝对差小于 4 × 10⁻¹² m/s。

## 复算四层定深网格

上文的小网格可用来检查参数。[完整复算](../scripts/verify_hydro.md)使用下列两站、四层和 15 × 13 网格。请用已通过摘要核验的文件，路径以当前目录为例。

```sh
moon run cmd/hydro --target js -- --atlas GSW-C --section=0,10,100,200 --domain=5,77,12,80,15,13 --objective=ct,6,2,0.2,75,120 D6904086_001.nc D6904087_001.nc
```

将 `ct,6` 替换为 `sa,35` 和 `sigma0,27`，并分别对调两站输入顺序。六次运行涉及 4,680 个网格与变量、站序组合，其中 1,440 项有效、3,240 项邻站不足。站序互换用于检验一致性。
