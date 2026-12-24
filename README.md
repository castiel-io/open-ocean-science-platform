# Tethys · 开放海洋科学平台

**Open Ocean Science Platform** · MoonBit · WebAssembly GC · JavaScript · Native

**把整片海洋装进浏览器。**

**[▶ Launch Tethys · 在线体验](https://castiel-io.github.io/open-ocean-science-platform/)**　无需安装。切到「地球」，点击海上的光点，镜头就会推进到浮标观测的水层。

Tethys 是用 MoonBit 构建的开源海洋科学全栈平台，将全球海洋观测、科学计算与三维地理分析融入同一套工具。你可以在浏览器中追踪数十年的全球海洋储热变化，也可以用实测温盐剖面模拟声波在深海中的传播，再用命令行复算。

- **全球气候与极端事件**　对比不同水层的热含量趋势，复算厄尔尼诺与拉尼娜的历史分期，用 30 年逐日海温建立基准，识别海洋热浪和冷事件。
- **观测检索与质量控制**　按海域和时间检索全球 Argo 目录，重建浮标轨迹，逐层核查温盐压记录。分块检索已在包含 [346 万条文件记录](docs/浮标案例与验证.md#水层与地形核查)的目录上验证。
- **海水热力学与层结**　按 TEOS-10 换算绝对盐度与保守温度，用 75 项比容近似式计算密度和声速，进一步求取混合层深度与水柱热含量。
- **洋流、水团与内波**　沿测线构建温盐断面，估算水团混合比例，筛选锋面候选区，计算相对地转输运与内波模态。
- **潮汐与海浪**　用实测水位拟合分潮，逐周回测预测误差。求解有限水深色散关系，模拟海浪向岸传播时波高和群速的变化。
- **水下声学与三维地形**　追踪折射声线，模拟多径反射与传播损失。拼接多级海底地形网格，将水层、断面与声线投影到同一地心坐标系。

各模块可以独立调用，也可以共用一组经过质控的观测。联合分析会记录选站条件、输入文件和计算参数，保留原始层号与缺测原因，便于逐层复核。

**数值验证**　五项海水物理量已与 GSW-C 逐项比对，覆盖 [1,734 层有效观测和 98 个标准样本](docs/浮标案例与验证.md#从浮标文件到海水物理量)。依据 ONI 和 RONI 复算的 [1,844 项冷暖季分类](docs/series.md#连续几个季节才标记暖段)均与 NOAA 历史表一致。

[三维工作台](browser/platform/README.md) · [快速运行](#快速运行) · [模块地图](#模块地图) · [使用自己的数据](#使用自己的数据) · [验证结果](#验证结果)

[![Tethys 三维工作台中的南太平洋剖面、海底地形和声线](browser/platform/preview.png)](https://castiel-io.github.io/open-ocean-science-platform/)

## 快速运行

**在线工作台**　[打开三维地球](https://castiel-io.github.io/open-ocean-science-platform/)，从 29 个站位的 31 条 Argo 剖面中选一条。光点重叠时可按日期和深度范围选择，也可用左侧「观测站位」切换。进入「水下声学 → 声道折返与反射」，调整发射角并拖动时间轴，观察声线如何随水层声速变化而弯曲。

在「数据中心 → 联合分析」点击「联合复算」，可逐站比较混合层内外对垂直测距偏差的贡献。自己的文件只在浏览器内处理。工作台还可读取部分 NetCDF-4/HDF5 文件，将符合条件的全球规则网格画成[地球热图](docs/browser.md#工作台文件与全球网格)。

**离线工作台**　使用 Node.js 24 和 MoonBit，在仓库根目录运行 `node browser/platform/build.mjs --download`，再打开 `browser/platform/Tethys.html`。首次构建会读取示例观测和指定版本的数表。之后可离线切换观测站、调整发射角、回放轨迹或导入自己的数据。[构建说明、数据来源和三个实验](browser/platform/README.md)

**命令行示例**　安装 [MoonBit](https://www.moonbitlang.com/) 后，在仓库根目录运行第一个示例。

```sh
moon run cmd/profile
```

这个命令行示例自带南太平洋和北大西洋两份 Argo 剖面，共 164 个观测层，无须另行下载数据。
程序输出混合层深度、热含量、声速最低点和声波往返时间。

声波从 10 米传到 1,000 米再返回，如果统一按 1,500 米/秒测距，偏差有多大？

| 观测剖面 | 模拟往返时间 | 单程距离偏差 |
|---|---:|---:|
| 南太平洋 · 5900400 | 1.325984 秒 | +4.49 米 |
| 北大西洋 · 6902746 | 1.310072 秒 | −7.45 米 |

同样的测距方法，在一处高估，在另一处低估。[查看观测数据、公式和复算方法](docs/浮标案例与验证.md#垂直声程)

还可以直接运行以下示例。

```sh
# 在指定经纬度附近选站，计算 3° 声线的折返点
moon run cmd/profile -- --near=-133,-32,100 --angle 3

# 比较海浪从深水进入浅水时的波高与群速
moon run cmd/waves

# 用合成水位拟合分潮，检验随后一天的预测
moon run cmd/tides

# 在含缺测的气候指数序列中识别连续暖段和冷段
moon run cmd/enso
```

## 模块地图

| 想做什么 | MoonBit 源码 | 使用指南 |
|---|---|---|
| 检索全球浮标目录，重建轨迹 | [catalog](catalog) · [profiles](profiles) | [选站与索引](docs/argo.md) |
| 读取 NetCDF，检查观测质量 | [argo](argo) · [pipeline](pipeline) | [文件与质控](docs/argo.md#直接读取-argo-文件) |
| 计算盐度、温度、密度、声速和层结 | [salinity](salinity) · [seawater](seawater) · [column](column) | [海水物性](docs/profiles.md) |
| 对比不同周期和深度的观测 | [changes](changes) · [observations](observations) | [定深对比](docs/profiles.md#比较两处相同深度的海水) |
| 建立断面，估算地转流、输运和内波模态 | [hydro](hydro) · [modes](modes) | [水文与动力](docs/hydro.md) |
| 计算声线折射、边界反射和传播损失 | [acoustics](acoustics) | [水声模型](docs/acoustics.md) |
| 分析波浪、潮汐和海洋气候事件 | [waves](waves) · [tides](tides) · [climate](climate) · [series](series) | [时序分析](docs/series.md) |
| 比较全球海平面和两极海冰的长期变化 | [sealevel](sealevel) · [seaice](seaice) | [卫星测高](docs/sealevel.md) · [海冰](docs/seaice.md) |
| 从流场追踪粒子，模拟溢油、漂移和微塑料沉降 | [currents](currents) · [drift](drift) | [洋流](docs/currents.md) · [漂移实验](docs/drift.md) |
| 估算海啸长波走时与风暴增水，分析河口羽流 | [coastal](coastal) · [estuary](estuary) | [近岸实验](docs/coastal.md) · [河口](docs/estuary.md) |
| 比较表层海水酸化情景，筛查低氧水样 | [carbonate](carbonate) · [oxygen](oxygen) | [碳酸盐平衡](docs/carbonate.md) · [溶解氧](docs/oxygen.md) |
| 计算水下光照，筛查叶绿素异常 | [optics](optics) | [海洋光学](docs/optics.md) |
| 比较风功率密度和波浪能流 | [series](series/energy.mbt) · [offshore](cmd/offshore) | [海上能源](docs/series.md#海上风能和波浪能) |
| 核查水深，拼接球面地形，投影分层数据 | [terrain](terrain) · [globe](globe) · [surface](surface) | [三维地球](docs/globe.md) |
| 在浏览器复算断面、并行计算海水物性 | [engine](browser/engine) · [bulk](bulk) | [浏览器与 Worker](docs/browser.md) |

## 使用自己的数据

### 从浮标文件开始

准备 Node.js 24 和一份本地 Argo 核心剖面文件。下面以浮标 5900400 的第 1 周期为例。

```sh
moon run cmd/argo --target js -- --levels D5900400_001.nc
```

输出为 JSON Lines，可逐层查看通过质控的观测和剔除原因。
进一步计算绝对盐度等物性时，需另备 [GSW-C 数表](docs/argo.md#从温盐压观测计算海水性质)。

[获取示例文件](docs/argo.md#直接读取-argo-文件) · [从目录复算断面](docs/browser.md#从目录复算一条断面) · [从实测水位和海温开始](docs/series.md)

### 在浏览器中调用

```sh
moon build browser/engine --target js --release
```

在安全上下文中使用同源 ES 模块。将本地选择的文件作为 `File` 数组传入即可。

```js
import { analyze } from "./browser/argo.mjs";

const rows = await analyze({ files, levels: true });
```

浏览器模块在本地处理观测文件。[构建说明、批量计算与 Worker 接口](docs/browser.md)

## 验证结果

使用 MoonBit 0.10.17 和 Node.js 24，从独立导出的源码运行测试。

| 运行环境 | 通过 | 复验命令 |
|---|---:|---|
| WebAssembly GC | 338 / 338 | `moon test --target wasm-gc` |
| JavaScript | 340 / 340 | `moon test --target js` |
| Windows 原生 | 338 / 338 | `moon test --target native` |
| Node.js 浏览器模块 | 53 / 53 | [构建后运行模块测试](docs/browser.md#在浏览器本地计算) |

各后端包含共用测试。独立数值对照使用 GSW-C 和公开海洋观测，具体样本、适用条件及误差见[浮标案例与验证](docs/浮标案例与验证.md)和各模块指南。

## 许可

源码采用 [Apache License 2.0](LICENSE)。第三方观测、数表和参考资料沿用各自条款，详见[数据与复现](docs/浮标案例与验证.md#数据与复现)。
