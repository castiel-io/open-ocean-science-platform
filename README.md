# Tethys · 开放海洋科学平台

**Open Ocean Science Platform**

把整片海洋装进浏览器。

## 运行 MoonBit 示例

同样是从 10 米深处到 1,000 米再返回，为什么按固定声速换算会在一处高估距离，在另一处低估距离？

安装 MoonBit 后，在仓库根目录运行以下命令。示例使用标准库和仓库内的两份 Argo 数据表，无需另行下载数据。已用 MoonBit 0.10.17 验证。

```sh
moon run cmd/profile
moon run cmd/waves
moon run cmd/enso
moon test
```

| 浮标 | 采样层数 | 模拟往返时间 | 按 1,500 m/s 换算的距离偏差 |
|---|---:|---:|---:|
| 南太平洋 5900400 | 55 | 1.325984 s | +4.49 m |
| 北大西洋 6902746 | 109 | 1.310072 s | −7.45 m |

[声程计算](acoustics/transit.mbt) · [示例入口](cmd/profile/main.mbt) · [真实剖面测试](cmd/profile/example_wbtest.mbt) · [公式与边界条件](docs/浮标案例与验证.md#垂直声程)

示例根据海压和纬度[计算深度并支持反算海压](seawater/depth.mbt)，采用[标准海洋静力关系](https://www.teos-10.org/pubs/gsw/pdf/p_from_z.pdf)，动力高度异常和海面位势修正均取零。程序从表中读取绝对盐度、保守温度和海压，用 [TEOS-10 比容 75 项近似式](https://www.teos-10.org/pubs/gsw/pdf/specvol.pdf#page=4)[计算密度和声速](seawater/state.mbt)。表中已有的密度、声速与深度只用于逐层测试。输入数值检查未涵盖近似式的[全部适用条件](https://www.teos-10.org/pubs/gsw/html/gsw_infunnel.html)。

[水柱诊断](column/diagnostics.mbt)从 10 m 向下寻找位密度异常 σ₀ 首次增加 0.03 kg/m³ 的位置，估算混合层深度。南太平洋为 124.86 m，北大西洋为 24.75 m。10–700 m 水柱相对保守温度 0 °C 的热含量分别为 29.91 和 48.80 GJ/m²。缺层或层间相距超过 100 m 时，程序不会跨过缺口积分。

南太平洋剖面在混合层以下的[最大正 N²](seawater/stratification.mbt)出现在 140–170 m，整条剖面温度变化最陡的区间在 259–289 m。[浮力频率平方](https://www.teos-10.org/pubs/gsw/pdf/Nsquared.pdf)同时取决于温度和盐度的变化。程序保留负值，只从完整层段中选取正峰。

用经纬度框选中南太平洋剖面。

```sh
moon run cmd/profile -- --box=-135,-34,-132,-31
```

边界按西、南、东、北排列，西界大于东界时跨越 180° 经线。[筛选与梯度计算](profiles/window.mbt)只处理随仓库提供的两条剖面。[水层与地形核查](docs/浮标案例与验证.md#水层与地形核查)列出更多观测的独立对照。

## 海浪进入浅水时，波高一定增加吗？

```sh
moon run cmd/waves -- --period 10 --height 0.1
```

从 200 米水深处出发，指定规则波周期（秒）与波峰至波谷的高度（米）。默认算例中，波高从 0.100 米降至水深 20 米处的 0.092 米，再升至水深 2 米处的 0.135 米。群速先升后降，每米波峰宽度的能量通量保持约 98.05 W。

[计算函数](waves/dispersion.mbt)求解有限水深的[线性波色散关系](https://coastalwiki.org/wiki/Shallow-water_wave_theory)，假设波浪垂直于等深线传播，海底缓变，无流、无耗散、无反射。密度取 1,025 kg/m³，重力加速度取 9.80665 m/s²。局部波高超过水深的 10% 或波长的 5% 时输出 NA。[测试](waves/dispersion_wbtest.mbt)覆盖深浅水极限和能量通量守恒。此模型未模拟破碎或实际海况。

## 连续几个季节才标记暖段？

```sh
moon run cmd/enso -- --values=0.4,0.5,0.7,0.8,0.6,0.5,NA,-0.7,-0.6
```

上面是合成示例。每项代表一个三个月滑动季的指数值（°C），中心月逐月递进，缺失项用 NA 占位。连续至少五季达到 +0.5 °C 或更高时，整段标暖。冷段门槛为 −0.5 °C 或更低。示例中的第 2–6 季标暖，缺测后的两季未达到持续期要求。

[分类函数](climate/phases.mbt)接受已发布的一位小数指数值。[测试](climate/phases_wbtest.mbt)覆盖阈值等号、断档和冷暖切换。用 1950 年 1 月至 2026 年 10 月的中心月核对 [NOAA ONI](https://www.cpc.ncep.noaa.gov/products/analysis_monitoring/enso/oni/v6/) 和 [RONI](https://www.cpc.ncep.noaa.gov/products/analysis_monitoring/enso/roni/) 历史表，两套指数共 1,844 个分类与 2026 年 12 月 24 日所取表格的标色一致。两种指数在 157 季的标记不同。近期数值可能修订。该示例复算历史表分类，未从海温网格重算指数。

## 从一枚浮标看深海声速

在南太平洋的一次观测中，从约 1194 米下潜到 1727 米，海水温度继续下降，声速却从 1483.59 米/秒回升至 1487.73 米/秒。温度、盐度与压力共同影响着声音在海水中的传播。

[阅读案例与计算方法](docs/浮标案例与验证.md) · [南太平洋 55 层](docs/argo-5900400.csv) · [北大西洋 109 层](docs/argo-6902746.csv)

两份表包含 Argo 调整后的温盐压观测和 GSW-C 计算的参考值。浮标原始文件已在浏览器和原生程序中完成读取验证。

## 同一枚浮标的三个观测周期

第 20 周期与第 1 周期相比，10 米处的保守温度高约 6.20 °C，1,200 米处只高约 0.04 °C。两个位置相距约 99 公里。怎样比较采样深度不同的剖面，又避免把缺测当成实际变化？

[查看定深对比与混合层深度](docs/浮标案例与验证.md#同一浮标的三个周期) · [查看 MoonBit 五项海水物理计算验证](docs/浮标案例与验证.md#从浮标文件到海水物理量)

验证覆盖 6 枚 Argo 浮标的 1,734 层观测和 98 个标准样本。
