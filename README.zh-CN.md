# Tethys · 开放海洋科学平台

[English](README.md) · **简体中文**

Tethys 是供海洋研究人员分析观测数据、复核计算结果的开源工作台。比如，MoonBit 能根据浮标实测的水温和盐度，算出不同深度的声速，模拟声音在海里的传播路径。

**[打开工作台，免安装](https://castiel-io.github.io/open-ocean-science-platform/)**，选「水下声学 → 折射声线」，把发射角从 **3°** 调到 **5°**，看看声线能否在观测范围内折返。

工作台和 [Mooncakes 上的 MoonBit 计算库](#moonbit-计算库)均为 **0.3.1**。在 JavaScript 中批量计算海水物性，可选独立发布的 [npm 包 0.1.0](#javascript-包)。

[![拖动发射角，三维声线与右侧传播曲线同步更新](browser/platform/demo.gif)](https://castiel-io.github.io/open-ocean-science-platform/)

[静态截图](browser/platform/preview.png) · [三维工作台](browser/platform/README.md) · [快速运行](#快速运行) · [模块地图](#模块地图) · [使用自己的数据](#使用自己的数据) · [验证结果](#验证结果)

## 快速运行

**先做一次声线实验。** 选「水下声学 → 折射声线」，保留默认站位 **5900400 / 1** 和 3° 发射角。右侧上、下折返点分别为 838.5 米和 1,556.1 米。调到 5° 后，上折返点变为 392.9 米，下折返点显示「—」。声线到达最深观测层（约 1,727 米）时仍未折返。暂停后点「文件 → 保存实验」，再用「打开实验」重算。[原始站位与数值核验](docs/casts-and-paths.md#中文说明)说明这些结果来自哪些观测层。

**查附近的浮标。** [打开工作台](https://castiel-io.github.io/open-ocean-science-platform/)，切到「地球」，点海域查附近观测，点光点打开实测剖面。工作台默认跟随浏览器首选语言。中文环境显示简体中文，其他语言环境显示英文。点「文件」旁的语言选择器，可选「自动」、中文或 English。浏览器允许本地存储时会记住手动选择。

**接着做实验**　点「文件 → 保存实验」下载 JSON，下次用「打开实验」恢复当前视图并复算。使用本地数据时请保留原件，实验文件里含文件名、摘要、站位和数值核对信息。使用内置或公开观测时可「复制场景链接」，收到链接的人能看到场景设置。按需剖面需联网加载。[保存和重开实验](browser/platform/README.md#保存和重开实验)

远景默认显示自然海面。用「海面 / 海床」切换到海底地形。内置 29 个站位的 31 条 Argo 剖面。在线版另有 [20 条可按需打开的剖面](browser/platform/data/nearby.json)。光点重叠时可按日期和深度范围选择。

选「海床」并拉近，49 个站位周围的全球底图会逐步切换到边长 192 km 的区域网格和 52 × 44.8 km 的[局部海床模型](browser/platform/modules/relief/SOURCES.md)。以马里亚纳海沟的 5905672 第 129 周期为例，浮标测到 1,982 m，模型海床深约 10,376 m，两者之间没有观测的部分会暗显。

**试试日界线。** 点地球上没有光点的位置，输入经度 `180`、纬度 `0`、半径 `100` km，查询后选择 **5903565 / 1**。这条 2011 年 7 月的观测有 906 个有效层，最深 1,794.16 m。导出结果会保留查询点、距离、来源和文件摘要。在线版按区域检索全球 Argo 目录快照。仅有目录信息的记录可从 Argo GDAC 下载原件，深度和兼容性须导入后核实。v0.1.0 单页未包含这项检索。

进入「水下声学 → 折射声线」，调整发射角，拖动回放进度条，观察声线如何随水层声速变化而弯曲。暂停回放后，空闲海面也会停止重绘。倍速只影响实验时间轴。水深按可读比例显示，声线按所选模型的边界计算，不会自动沿三维海床反射。

在在线工作台打开「数据中心 → 联合分析」，将「复算方式」设为「多站断面」，点击「联合复算」。在北大西洋测线上点选站位和深度，查看定深值来自哪几层观测。切换到南印度洋，可看到缺层时为什么不能给出全线输运。[查看站序、插值方法和参考面](browser/platform/README.md#多站断面)。

**跟着声线走。** 在「水下声学 → 沿程传播」打开北大西洋三站。金线使用沿程声速，虚线固定首站剖面。两条声线走到约 434 km 处，深度相差约 308 m。切换到「北冰洋陆坡 · 单站」，可单独看海底反射的影响。[计算方法、假设和验证](docs/acoustics.md#沿程传播)。

**比较不同年份的一月。** 进入「气候与海冰 → 区域变化」，点按年份查看北大西洋浮标的采样位置。可选两段年份和六个压力层。100 dbar 层的样本中，2015–2024 年一月的原位温度距平比 2005–2014 年高 0.784 °C。每格每年一月仅有一两条剖面。[抽样方法与局限](browser/platform/data/regional.zh-CN.md) · [用 npm 和 mooncakes 复算](browser/platform/test/consumers/README.md#复算说明)。

在「数据中心 → 联合分析」点击「联合复算」，可逐站比较混合层内外对垂直测距偏差的贡献。自己的文件只在浏览器内处理。工作台还可读取部分 NetCDF-4/HDF5 文件，将符合条件的全球规则网格画成[地球热图](docs/browser.md#工作台文件与全球网格)。

**[下载 v0.3.1 单文件工作台](https://github.com/castiel-io/open-ocean-science-platform/releases/download/v0.3.1/Tethys.html)**，保存后用支持 WebGL 2 的现代浏览器打开，即可断网体验内置实验。全球目录检索和按需剖面请使用在线版。五条沿程传播预设可直接断网计算。导入新的 Argo 文件、联合分析、断面复算和自选传播路线会按需联网获取并校验两份 GSW-C 数表。如需这些功能也能离线使用，请[使用数表在本机构建](browser/platform/README.md#构建单页)。

### JavaScript 包

从 [npm](https://github.com/castiel-io/open-ocean-science-platform/blob/main/browser/package/README.md) 安装零依赖 ES 模块。支持 Node.js 24 及以上版本和现代浏览器，附带 TypeScript 声明。离线安装可先[下载 v0.1.0 压缩包](https://github.com/castiel-io/open-ocean-science-platform/releases/download/v0.1.0/tethys-0.1.0.tgz)。

```sh
npm i @castiel-io/tethys@0.1.0
```

将以下四行保存为 `sample.mjs`，用 Node.js 24 运行 `node sample.mjs`。

```js
import { evaluateBatch, fields } from '@castiel-io/tethys'
const sample = Float64Array.of(35, 10, 1000, 30)
const values = await evaluateBatch(sample, { backend: 'js' })
console.log(Object.fromEntries(fields.map((key, i) => [key, values[i]])))
```

每行依次输入绝对盐度（g/kg）、ITS-90 原位温度（°C）、海压（dbar）和纬度（°，北纬为正）。请先完成质控并把实用盐度换算为绝对盐度。每行返回保守温度、原位密度、位密度异常 σ₀、声速、热膨胀系数、盐收缩系数和深度。示例的原位密度约为 **1,031.31 kg/m³**，声速约为 **1,505.94 m/s**。[浏览器 ES 模块示例](browser/package/README.md#browser-modules) · [包接口与构建说明](browser/package/README.md) · [输出单位与批量计算](docs/browser.md#多线程批量计算海水物性)

### MoonBit 计算库

在已有 MoonBit 项目中从 [mooncakes](https://mooncakes.io/docs/castiel-io/tethys) 添加 Tethys。计算库包含 29 个可导入的包，不含命令行、浏览器工作台或数据集。

```sh
moon add castiel-io/tethys@0.3.1
```

[用海水温盐计算声速](README.mbt.md#a-first-calculation) · [海水物性 API](https://mooncakes.io/docs/castiel-io/tethys/seawater) · [下载计算库 ZIP](https://github.com/castiel-io/open-ocean-science-platform/releases/download/v0.3.1/castiel-io-tethys-0.3.1.zip)

在 Git 工作区运行 `python scripts/check_moon_package.py`，可逐项核对归档内容并用 JS 和 Wasm GC 运行示例。

### 命令行示例

安装 [MoonBit](https://www.moonbitlang.com/download/)（moonc 1.0.0-rc3 或更高版本）后，在仓库根目录运行第一个示例。

```sh
moon run cmd/profile
```

示例自带南太平洋和北大西洋两份 Argo 剖面，共 164 个观测层，无须另行下载数据。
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

**核查 BGC-Argo 的 pH 误差。** 在源码目录执行 `moon run cmd/phcheck --target js --release --frozen -- BD1902489_001.nc`，检查本地 B 剖面。即使质量码为 1，也会提示 pH 误差疑似套用硝酸盐公式的情况。[证据、样本与复算](docs/argo-ph.md#中文说明)。

用 Python Playwright 和本地工作台[在命令行批量复算保存的实验](browser/platform/README.md#命令行批量复算)。

## 模块地图

MoonBit 负责观测质控、海水物性计算和单剖面声线追踪，支持 JavaScript、WebAssembly GC 和原生编译。工作台另用 JavaScript 实现沿程声线求解、部分 HDF5 格式读取和区域统计。[计算分工与源码](docs/validation.md#计算分工)

- **全球气候与极端事件**　对比数十年来全球不同水层的热含量趋势，复算厄尔尼诺与拉尼娜的历史分期，用 30 年逐日海温建立基准，识别海洋热浪和冷事件。
- **观测检索与质量控制**　按海域和时间检索全球 Argo 目录，重建浮标轨迹，逐层核查温盐压记录。分块检索已在包含 [346 万条文件记录](docs/浮标案例与验证.md#水层与地形核查)的目录上验证。
- **海水热力学与层结**　按 TEOS-10 换算绝对盐度与保守温度，用 75 项比容近似式计算密度和声速，进一步求取混合层深度与水柱热含量。
- **洋流、水团与内波**　沿测线构建温盐断面，估算水团混合比例，筛选锋面候选区，计算相对地转输运与内波模态。
- **潮汐与海浪**　用实测水位拟合分潮，逐周回测预测误差。求解有限水深色散关系，模拟海浪向岸传播时波高和群速的变化。
- **水下声学与三维地形**　追踪折射声线，模拟多径反射与传播损失。拼接多级海底地形网格，将水层、断面与声线投影到同一地心坐标系。

各模块可以独立调用，也可以共用一组经过质控的观测。联合分析会记录选站条件、输入文件和计算参数，保留原始层号与缺测原因，便于逐层复核。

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
| 比较表层海水酸化情景，跨周期对照 BGC-Argo 溶解氧、低氧层与温密结构 | [carbonate](carbonate) · [oxygen](oxygen) | [碳酸盐平衡](docs/carbonate.md) · [溶解氧](docs/oxygen.md) · [跨周期比较](docs/oxygen.md#同一浮标跨周期比较) · [工作台实测示例](browser/platform/README.md#实测溶解氧) |
| 用 BGC-Argo 同层观测对照叶绿素峰值、溶解氧与温密结构 | [oxygen](oxygen) · [argo](argo) | [墨西哥湾实测剖面](docs/oxygen.md#叶绿素与垂向生态结构) |
| 从浮标实测光照估算真光层深度和衰减，对照叶绿素峰值 | [optics](optics) · [argo](argo) | [巴芬湾与地中海](docs/optics.md#实测光照与叶绿素) |
| 计算水下光照，筛查叶绿素异常 | [optics](optics) | [海洋光学](docs/optics.md) |
| 比较风功率密度和波浪能流 | [series](series/energy.mbt) · [offshore](cmd/offshore) | [海上能源](docs/series.md#海上风能和波浪能) |
| 核查水深，拼接球面地形，投影分层数据 | [terrain](terrain) · [globe](globe) · [surface](surface) | [三维地球](docs/globe.md) |
| 在浏览器复算断面、并行计算海水物性 | [engine](browser/engine) · [bulk](bulk) | [浏览器与 Worker](docs/browser.md) |

## 使用自己的数据

### 从浮标文件开始

准备 Node.js 24 和一份本地 Argo 核心剖面文件。`cmd/argo`、`browser/argo.mjs` 和对应的 Worker 接受 CDF-1 或 CDF-2。工作台可先把兼容的 NetCDF-4 剖面转换为 CDF-1。下面以浮标 5900400 的第 1 周期为例。

```sh
moon run cmd/argo --target js -- --levels D5900400_001.nc
```

输出为 JSON Lines，可逐层查看通过质控的观测和剔除原因。
进一步计算绝对盐度等物性时，需另备 [GSW-C 数表](docs/argo.md#从温盐压观测计算海水性质)。

[获取示例文件](docs/argo.md#直接读取-argo-文件) · [从目录复算断面](docs/browser.md#从目录复算一条断面) · [从实测水位和海温开始](docs/series.md)

### 在浏览器中调用

将 `node_modules/@castiel-io/tethys/` 下的内容完整放在网站的 `/package/` 路径，保留 `_build/` 子目录。通过 HTTPS 或 localhost 打开页面。在 `<script type="module">` 里，将用户选取的本地文件以 `File` 数组传入。

```js
import { analyze } from '/package/index.mjs'
const rows = await analyze({ files, levels: true })
```

浏览器在本地处理观测文件。如使用仓库源码，请先执行 `moon build browser/engine --target js --release`，再从仓库根目录引入 `./browser/argo.mjs`。[批量计算与 Worker 接口](docs/browser.md)

## 验证结果

[![Release](https://img.shields.io/github/v/release/castiel-io/open-ocean-science-platform)](https://github.com/castiel-io/open-ocean-science-platform/releases/latest) [![npm](https://img.shields.io/npm/v/%40castiel-io%2Ftethys)](https://github.com/castiel-io/open-ocean-science-platform/blob/main/browser/package/README.md) [![mooncakes](https://img.shields.io/badge/mooncakes-0.3.1-6845c4)](https://mooncakes.io/docs/castiel-io/tethys) [![Tests](https://github.com/castiel-io/open-ocean-science-platform/actions/workflows/tests.yml/badge.svg)](https://github.com/castiel-io/open-ocean-science-platform/actions/workflows/tests.yml)

[逐项复算入口](docs/validation.md#reproduction-index) · [重建一月样本的筛选过程](docs/january-replay.md) · [缓存何时更快、何时更慢](docs/performance.md)

**数值验证**　五项海水物理量已与 GSW-C 逐项比对，覆盖 [1,734 层有效观测和 98 个标准样本](docs/浮标案例与验证.md#从浮标文件到海水物理量)。依据 ONI 和 RONI 复算的 [1,844 项冷暖季分类](docs/series.md#连续几个季节才标记暖段)均与 NOAA 历史表一致。

在源码根目录运行 `python scripts/verify_science.py --download` 可逐项复算上述三组结果。只核对冷暖季分类可离线运行 `python scripts/verify_science.py --enso-only`。[环境、数据来源、误差与复算方法](docs/validation.md#中文复算)

对照[两台 BGC-Argo 浮标的首周期剖面](docs/oxygen.md#最低氧处有没有同压硝酸盐)，在各自的最低氧读数处，5904655 有同压硝酸盐实测，1902489 缺测。

下表为使用 MoonBit 1.0.0-rc3 和 Node.js 24 的测试记录。最新自动测试状态见页首 Tests 徽章。

| 运行环境 | 通过 | 复验命令 |
|---|---:|---|
| WebAssembly GC | 366 / 366 | `moon test --target wasm-gc` |
| JavaScript | 369 / 369 | `moon test --target js` |
| Windows 原生 | 366 / 366 | `moon test --target native` |
| Node.js 浏览器模块 | 54 / 54 | [构建后运行模块测试](docs/browser.md#在浏览器本地计算) |

各后端包含共用测试。独立数值对照使用 GSW-C 和公开海洋观测，具体样本、适用条件及误差见[浮标案例与验证](docs/浮标案例与验证.md)和各模块指南。

## 许可

[v0.3.1 发行页](https://github.com/castiel-io/open-ocean-science-platform/releases/tag/v0.3.1) · [软件引用信息](CITATION.cff)。请另行引用实际使用的数据集。

源码采用 [Apache License 2.0](LICENSE)。第三方观测、数表和参考资料沿用各自条款，详见[数据与复现](docs/浮标案例与验证.md#数据与复现)。
