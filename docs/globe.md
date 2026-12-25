# 海岸、水深与三维地球

[返回模块地图](../README.md#模块地图)

命令从仓库根目录运行。下文的几何接口输出坐标、标量和网格索引，供渲染程序使用。加载方法见[浏览器指南](browser.md)。

## 工作台的多尺度地形

在[在线工作台](https://castiel-io.github.io/open-ocean-science-platform/)选择「地球 → 海床」，拉近到当前站位。全球使用 ETOPO1 降采样图。站位周围按顺序叠入 ETOPO 2022 区域网格和局部网格，边缘渐变只影响着色。切开后显示局部三维海床。[数据来源与重建方法](../browser/platform/modules/relief/SOURCES.md)列出了实际覆盖范围。

- [坐标变换](../browser/platform/src/geo-frame.js)采用半径 6,371 km 的球体。站位为原点，局部坐标向东、向北为正。点选和标记使用同一相机矩阵及其逆变换。经度统一到半开区间 [−180°, 180°)。跨日界线时，横轴仍按距站公里数递增。
- 「三维海洋 → 海底地形」的东西、南北剖面使用局部网格中心行和中心列。移动指针可核对经纬度。导出的 `regional.depthM` 从西北角起逐行向东、向南排列，深度向下为正。中心海床、最深观测及两者之差独立存储。差值为观测深度减模型深度。垂向夸张只改变显示。
- 「计算球面网格」保留全球粗网格上的三角面、交点和剖切结果。另在同一方位的大圆上对局部网格做双线性插值，在边界内绘制第二条曲线。导出 `mesh.localSection` 的横轴是沿所选方位的有符号距离（km），纵轴是向上为正的高程（m）。两套模型的分辨率和深度范围不同，不能用粗网格校正深海沟的局部水深。
- 在仓库根目录运行 `node browser/platform/test/geo-frame.mjs` 核对全球点选和网格坐标。准备好含附近观测的在线构建和 Playwright 后，运行 `python -B browser/platform/test/multiscale.py <URL>`，实测日界线、黄海和马里亚纳海沟的海床、图表与导出。

## 核对观测位置、海岸与水深

```sh
moon run cmd/terrain --target js -- profile.nc
moon run cmd/terrain --target js -- profile.nc --coast=coastline.shp --etopo=samples.json
```

[地形核查](../terrain/profile.mbt)每次读一份 Argo 文件，要求主剖面定位 QC 为 1，合并同位置的合格层。仅给观测文件时也会输出最深观测和 `etopo1_request`，后者是原位置与周围九格的采样参数，跨极点时为空。程序不联网。

两个附加文件可分别使用。海岸为解压后的二维 PolyLine Shapefile，须事先确认坐标是经度、纬度（度）。距离是到所给折线的球面最短距离，简化线和漏岛会影响结果。地形为按上述参数从 ETOPO1 获取的最近邻 getSamples 响应。请核对来源图层和缺测码，程序检查采样位置、分辨率及中心值。

九格全在海平面以下时，`margin_m` 是九格最浅水深减去最深观测深度，正值标记 `above_all_nine`，零或负值标记 `check` 供复核。其余情况区分缺合格层、混合格和全干格。该余量受地形分辨率和定位影响，不能作为实际离底距离或剔除观测的依据。

### 球面分块与射线拾取

[地形几何](../surface/request.mbt)使用与声线一致的地心坐标。经纬网第 0 级有 4×2 个瓦片，向东和向北编号，每升一级每个瓦片分成四块，最高 16 级。`tile` 返回所在瓦片、边界、父子及邻块。射线从 `origin_m` 出发，`direction` 为地心坐标系中的方向向量。未命中时 `hit` 为空。

```js
import { surface } from "./browser/surface.mjs";
const cell = surface({op: "tile", level: 3, lon: 179.9, lat: -10});
const ray = {origin_m: [7000000, 0, 0], direction: [-1, 0, 0]};
const { hit } = surface({op: "sphere", ...ray});
worker.postMessage({id: 5, surface: {op: "sphere", ...ray}});
```

`mesh` 接收 `level, x, y, n, heights_m`。输入 n×n 个高程（米，向外为正），从南到北逐行自西向东排列，缺测用 null。相邻瓦片低一级时可用 `stitch: ["west"]` 等指定拼接边。`etopo` 接收 `lon, lat, response`，其中 response 为原始采样 JSON 对象。两者返回顶点、三角面和样本索引，可同时传入射线求最近可见交点。平面三角形与球面间存在弦高差，粗网格上的交点高程不能当作实测值。

### 按相机位置选择地形精度

```js
const camera = {op: "view", origin_m: [12000000, 0, 0], direction: [-1, 0, 0],
  up: [0, 0, 1], fov_y_deg: 55, width: 1280, height: 720,
  tile_px: 180, max_level: 12, max_tiles: 128, max_checks: 2048};
const selection = surface(camera);
```

`view` 剔除视锥外和地平线下的瓦片，按预计屏幕跨度细分。`tile_px` 用于选级，不能作为误差上限。预算不足时保留较粗的父格，`limited` 标明原因。输出瓦片的 `level, x, y, stitch` 可交给 `mesh`，相邻瓦片的层级差不超过 1。默认高程范围为 −12,000 至 10,000 米，裁剪假定最低高程处的球体不透明。请用 `elevations_m` 覆盖实际地形的高程范围。

### 调度地形缓存

```js
const frame = surface({op: "schedule", view: camera, capacity: 256,
  max_loads: 8, max_pending: 16, resident: [], pending: []});
```

`resident` 按最近使用在前排列，`pending` 记录在途请求，均使用 `{level, x, y}`。容量为 16–2048 格，含在途预留。目标格最多占一半容量，以便保留父格。每次可新载 0–64 格，最多同时在途 1–128 格。宿主先执行 `cancel/evict`，保留 `keep/wait`，再执行 `load`，下次传回实际状态。调度器本身不下载文件。`coverage` 每项的 `source` 是已到位的本格或最近祖先，缺失时为空。祖先数据需按目标格裁切重采样再拼接。不同数据源和采样规格分别调度。

### 连续地形和定深数据层

使用同一坐标原点拼接一组瓦片。下例包含一块粗网格和紧邻它的两块细网格，演示两层标量的投影。

~~~js
import { surface } from "./browser/surface.mjs";
const grids = [[1, 2, 1], [2, 6, 2], [2, 6, 3]].map(([level, x, y]) => ({
  level, x, y, heights_m: Array(9).fill(-500),
  values: [Array(9).fill(19), Array(9).fill(12)]
}));
const patch = surface({ op: "patch", origin_m: [6371001, 0, 0],
  n: 3, depths_m: [10, 100], grids });
~~~

每个网格从西南角开始，先向东再向北排列。n 为 3–65 的奇数。heights_m 以米计，向上为正。depths_m 可省略或指定最多 16 个严格递增的水深（0–12000 米），values 按深度提供同一变量的各层数据。空值用 null。输入和展开后的格点数分别乘以层数加一，均不得超过 32768。单次请求仍受 262144 个 UTF-16 码元的约束。

传入调度结果的 coverage 时，使用 grids 中已加载的本格或祖先网格，按目标范围双线性重采样。参与插值的节点有缺测时该值留空。source 为空的目标列入 missing。省略 coverage 时直接按 grids 拼接。相邻目标最多相差一级，细边的中间节点同时进入粗侧三角形。共点采用来源等级更高的数据，在同一节点并列最高等级的来源须一致。多个独立请求间不共享边界，需一起拼接的相邻格应放在同一请求中。

terrain 和 layers 共享节点编号，tiles 中的 indices 将各格采样点对应到全局编号。terrain.values 表示高程。陆地、海底以下和缺测处不输出对应层的三角形。high_m 和 low_m 分别保留相对原点的单精度高位和余量，各分量用双精度相加再加回 origin_m 可恢复地心坐标。深度为节点处的径向深度，三角面内部仍采用平面近似。

### 沿射线拾取或沿平面剖切

[空间拾取](../surface/probe.mbt)和[平面剖切](../surface/slice.mbt)使用与 `patch` 相同的网格、深度、缺测规则和可选的 `coverage`。下面在赤道附近用两层示例标量分别查询一个观测方向和一个剖面。

~~~js
import { surface } from "./browser/surface.mjs";
const data = {
  n: 3, depths_m: [10, 100],
  grids: [{ level: 14, x: 32768, y: 16384,
    heights_m: Array(9).fill(-300),
    values: [Array(9).fill(19), Array(9).fill(12)] }]
};
const ray = surface({ ...data, op: "probe",
  origin_m: [6372000, 150, 100], direction: [-1, 0, 0] });
const section = surface({ ...data, op: "slice",
  normal: [0, 0, 1], offset_m: 100 });
~~~

`probe` 返回近半球最近的正面地形交点 `terrain` 和各层的 `layers[i].hit`。地形会遮挡后面的水层，允许水层与海底相接。无交点时为 null。交点含地心坐标 `point_m`、经纬度、径向高程 `elevation_m`、沿射线的距离 `distance_m`、与同一输入的 patch 对应的节点编号 `indices`、重心权重 `weights` 和插值结果 `value`。地形的插值高程与平面三角形内部的径向高程会有弦高差。

`slice` 取满足 `单位法向量 · 地心坐标 = offset_m` 的平面，偏移量带符号，绝对值最多 700 万米。地形和各水层各自返回交点数组 `points` 与线段端点编号 `segments`。共享边交点合并，孤立相切点略去，共面三角形的每条边只保留一次。全部层合计最多 8192 段。两种查询仅计算已有三角面，缺格列入 `missing`，不跨缺测或在相邻深度之间补值。
