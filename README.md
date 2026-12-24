# Tethys · 开放海洋科学平台

**Open Ocean Science Platform**

把整片海洋装进浏览器。

Tethys 源码采用 [Apache License 2.0](LICENSE)（`Apache-2.0`）。第三方观测数据、参考资料和工具各自适用原有条款，数据来源见[浮标案例](docs/浮标案例与验证.md)。

## 运行 MoonBit 示例

同样是从 10 米深处到 1,000 米再返回，为什么按固定声速换算会在一处高估距离，在另一处低估距离？

安装 MoonBit 后，在仓库根目录运行以下命令。示例使用标准库和仓库内的两份 Argo 数据表，无需另行下载数据。已用 MoonBit 0.10.17 验证。各命令都可加 `-- --help` 查看参数。无效参数返回状态码 2，地理筛选没有命中仍算正常完成。退出状态由[命令行适配代码](cmd/cli/status.mbt)设置，Wasm GC 端使用 moonrun 的宿主接口。

```sh
moon run cmd/profile
moon run cmd/waves
moon run cmd/tides
moon run cmd/enso
moon test
```

| 浮标 | 采样层数 | 模拟往返时间 | 按 1,500 m/s 换算的距离偏差 |
|---|---:|---:|---:|
| 南太平洋 5900400 | 55 | 1.325984 s | +4.49 m |
| 北大西洋 6902746 | 109 | 1.310072 s | −7.45 m |

[声程计算](acoustics/transit.mbt) · [示例入口](cmd/profile/main.mbt) · [真实剖面测试](cmd/profile/example_wbtest.mbt) · [公式与边界条件](docs/浮标案例与验证.md#垂直声程)

示例根据海压和纬度[计算深度并支持反算海压](seawater/depth.mbt)，采用[标准海洋静力关系](https://www.teos-10.org/pubs/gsw/pdf/p_from_z.pdf)，动力高度异常和海面位势修正均取零。程序读取表中的绝对盐度、原位温度和海压，先按等熵条件和位焓[求零海压位温和保守温度](seawater/temperature.mbt)，再用 [TEOS-10 比容 75 项近似式](https://www.teos-10.org/pubs/gsw/pdf/specvol.pdf#page=4)[计算密度和声速](seawater/state.mbt)。表中的保守温度、密度、声速与深度只用于逐层测试。输入数值检查未涵盖近似式的[全部适用条件](https://www.teos-10.org/pubs/gsw/html/gsw_infunnel.html)。

[实用盐度换算](salinity/salinity.mbt)支持显式给定盐度异常比，或用当地海压和经纬度查询[外部数表](salinity/atlas.mbt)。分区与插值参照 [TEOS-10 绝对盐度说明](https://www.teos-10.org/pubs/gsw/pdf/SA_from_SP.pdf)。无可用格点时返回缺测，仓库不含地理数表。

[水柱诊断](column/diagnostics.mbt)从 10 m 向下寻找位密度异常 σ₀ 首次增加 0.03 kg/m³ 的位置，估算混合层深度。南太平洋为 124.86 m，北大西洋为 24.75 m。10–700 m 水柱相对保守温度 0 °C 的热含量分别为 29.91 和 48.80 GJ/m²。缺层或层间相距超过 100 m 时，程序不会跨过缺口积分。

南太平洋剖面在混合层以下的[最大正 N²](seawater/stratification.mbt)出现在 140–170 m，整条剖面温度变化最陡的区间在 259–289 m。[浮力频率平方](https://www.teos-10.org/pubs/gsw/pdf/Nsquared.pdf)同时取决于温度和盐度的变化。程序保留负值，只从完整层段中选取正峰。

可以用经纬度框或距指定位置的半径选中南太平洋剖面。两个条件同时传入时取交集。

```sh
moon run cmd/profile -- --box=-135,-34,-132,-31
moon run cmd/profile -- --near=-133,-32,100
```

边界按西、南、东、北排列，西界大于东界时跨越 180° 经线。[半径查询](profiles/near.mbt)依次输入经度、纬度、半径（km），按半径 6,371 km 的球体算大圆距离，由近到远显示。默认查询仓库提供的两条剖面。[批量查询](profiles/near.mbt)可复用 5° 网格索引，默认只接收位置质量码 1，允许显式纳入估算位置（8）。[水层与地形核查](docs/浮标案例与验证.md#水层与地形核查)列出更多观测的独立对照。

## 在全球目录里找观测文件

把 [Argo GDAC 核心剖面索引](https://data-argo.ifremer.fr/ar_index_global_prof.txt.gz) 保存到本地。以下命令用 Node.js 24 流式解压和查询，也可传入解压后的八列 `.txt` 文件。

```sh
moon run cmd/catalog --target js --release -- --wmo=5900400 --box=-135,-34,-132,-31 ar_index_global_prof.txt.gz
moon run cmd/catalog --target js --release -- --start=2026-12-01 --end=2026-12-23 --box=170,-10,-170,10 --limit=200 ar_index_global_prof.txt.gz
moon run cmd/catalog --target js --release -- --near=-179,0,600 --limit=0 ar_index_global_prof.txt.gz
```

[查询](catalog/scan.mbt)取各条件的交集。经纬框依次为西、南、东、北，西界大于东界时跨越 180° 经线。半径按经度、纬度、公里输入。还可用 `--cycle` 选周期、`--direction=A` 选上升或 `--direction=D` 选下沉。`--start`、`--end` 限定观测时间，`--changed-from`、`--changed-to` 限定文件更新时间，均按 UTC、含端点，接受 YYYY-MM-DD 或 YYYYMMDDhhmmss。

首行 `catalog` 给出扫描、命中和实际返回条数。其余 `entry` 按观测时间从早到晚排列，同刻保持原顺序，缺时间的排最后。默认返回最早 100 条，`--limit` 可取 0–100000，0 仅统计。缺位置或坐标越界的条目不参与空间检索。经度超过 180° 且不超过 360° 时会换算并标记 `wrapped`。

`file` 是相对 GDAC 的 `dac/` 目录的路径，`mode` 取自文件名前缀。目录只定位文件，时间、位置和各层的质量需要用原始剖面核查。查询不会下载观测文件。

重复查询同一目录时，可向 [GridBuilder](catalog/grid.mbt) 分块传入解压后的内容，调用 `finish()` 建立内存索引。`grid.query(options)` 先筛 5° 网格，再逐条核对；`scanned` 只统计候选记录。`grid.counts()` 由南向北排列 36 行，每行自西向东 72 格，±180° 同归首列。`grid.unlocated` 单列缺位置或坐标越界的记录。索引保留全部记录，单次查询或内存有限时宜用流式扫描。

### 增量更新本地浮标缓存

```js
import { openCache } from "./browser/cache.mjs";
const base = await openCache(cacheFile);
const result = await base.update({ upsert: changedRows, remove: removedPaths });
const next = await openCache(result.file);
const replay = await base.update(result.patch);
```

`upsert` 接受无表头、无换行的 GDAC 核心目录八列记录，`remove` 接受精确相对路径。未提及的行保留，已有记录原位替换，新路径按请求顺序追加。改名时显式删除旧路径并新增新路径。相同行计入 `unchanged`，有差异的行必须有更新的 `date_update`。同一请求重复路径、原缓存中目标重名、删除目标不存在、读取到损坏的块都会让整批失败。每批 1–4096 项，每项最多 4096 个 ASCII 字符，总计最多 4 MiB。改写旧块超过 32 MiB 时请拆分批次。

缓存打开后，更新只读取相关浮标的数据块并重写目录。结果含新缓存 `file`、可单独保存的补丁 `patch` 和 `scanned/inserted/replaced/removed/unchanged` 计数。原文件不变。重放补丁需要保留对应的原缓存，连续补丁按顺序应用。补丁校验使用 Web Crypto，需要安全上下文，可检测错配和意外损坏，不能验证来源。请使用可信的本地数据。

Worker 打开缓存后发送 `{id, cache: "update", changes: {upsert, remove}}`，也可将 `changes` 换成补丁 Blob。成功时自动切换到新缓存并返回更新结果，失败时保留上次打开的缓存。

### 从目录重建浮标轨迹

```sh
moon run cmd/catalog --target js --release -- --track --wmo=5900400 ar_index_global_prof.txt.gz
```

[轨迹](catalog/track.mbt)一次只看一枚浮标的一个方向，默认上升，下降用 `--direction=D`。浏览器流式扫描、网格和分块缓存都可用 `{track: 1, wmo: "5900400"}` 查询。可叠加时间或空间筛选，编号是否重复以筛选后命中的记录为准。不接受 `limit`，超过十万条时拒绝整条轨迹。

逐点的 `fix` 包含目录条目、地心米坐标和跨 180° 连续的经度。仅连接时间递增、周期编号相邻且唯一的有效点，缺位置、缺时间、重复编号、同刻和周期跳号均断开。最后一行 `track` 汇总有效点、段数和各段球面距离之和。位移除以秒数仅表示两次定位之间的平均位移速率，无法反映水下实际路线或直接测得的海流。位置和时间质量仍须查原始观测。

## 直接读取 Argo 文件

准备 Node.js 24，将 Argo 浮标 5900400 的[第 1 周期](https://data-argo.ifremer.fr/dac/aoml/5900400/profiles/D5900400_001.nc)和[第 10 周期](https://data-argo.ifremer.fr/dac/aoml/5900400/profiles/D5900400_010.nc)保存到当前目录。

```sh
moon run cmd/argo --target js -- D5900400_001.nc D5900400_010.nc
moon run cmd/argo --target js -- --levels D5900400_001.nc
```

[读取器](argo/profile.mbt)支持 [Argo 3.1 核心剖面](https://argo.ucsd.edu/data/how-to-use-argo-files/)的 [CDF-1 和 CDF-2（64 位偏移）](https://docs.unidata.ucar.edu/netcdf-c/current/file_format_specifications.html)。`N_PROF` 可以是固定维，也可以是各剖面变量的首维记录轴。记录轴必须给出确定的剖面数并包含完整的交错记录。`N_LEVELS` 和字符串长度均须固定。每批 1–32 个文件，每个至多 16 MiB，合计至多 20 万个观测层位。仅采纳延时模式 D 的调整值，要求位置及温盐压质量码均为 1，时间质量码为 1 或 8（估算）。不支持打包变量、未知记录数的流式文件、CDF-5 或 NetCDF-4/HDF5。

输出为 JSON Lines，每条 `profile` 保留采样方式、质量码、通过层数和各类剔除数。`--levels` 增加通过的 `level` 和逐层剔除的 `rejected`，剖面与层号从 0 开始。整条跳过的剖面只给出状态。重复输入或文件损坏时整批报错。

### 从温盐压观测计算海水性质

将 [GSW-C 指定版本](https://github.com/TEOS-10/GSW-C/tree/585a98bc5721cbf17675b4495438c784ba4f8e87)中的 `gsw_saar_data.h` 和 `gsw_internal_const.h` 原样保存在同一目录。以下命令假设该目录名为 `GSW-C`。程序校验文件内容，只读取数值，不执行其中的代码。

```sh
moon run cmd/argo --target js -- --atlas GSW-C --levels D5900400_001.nc
```

[逐层换算](observations/convert.mbt)给出深度、绝对盐度、保守温度、密度、声速和 σ₀。剖面摘要给出混合层深度 `mld_m` 和 10–700 m 热含量 `heat_j_m2`。未指定 `--atlas` 时这些量为 `null`，仍可查看质控结果。指定了数表但校验失败或有合格观测层无法换算，整批报错。水柱覆盖不足时，对应诊断量为 `null`。

### 从同一条剖面看声速和层结

```sh
moon run cmd/argo --target js -- --atlas GSW-C --science D5900400_001.nc
moon run cmd/argo --target js -- --atlas GSW-C --path=10,700,3 D5900400_001.nc
```

`--science` 为每条有合格观测层的主、副剖面分别输出一条 [science 记录](pipeline/science.mbt)。默认算 10–1,000 m 的垂直声程，并从该剖面的最低声速采样点向上和向下各发射一条与水平面成 2° 的声线。`--path` 按顺序指定垂直声程起点、终点（米）及独立的声线角度（0.1–10°）。浏览器可传 `science: true` 或 `science: { topM: 10, bottomM: 700, angleDeg: 3 }`。

- `minimum` 保留原始层号和最低声速。`vertical` 给出单程、往返时间和固定声速换算误差。缺层、层间距超过 100 m 或覆盖不足时，该段声程为 `null`。
- `rays` 区分折返、触及临界速度、缺层和观测边界。两支都折返才给出完整周期，周期距离指水平方向的传播距离。
- [层结分析](analysis/summary.mbt)分别统计整条剖面（`all`）和混合层以下完整层段（`below_mld`）。记录温盐梯度绝对值峰、最大正位密度梯度和最大正 N²，保留各自层号与符号。N² 及温度和盐度贡献的单位为 s⁻²。海压误差区间重叠和负 N² 单独计数，不据此判定翻转。

### 同一浮标在不同周期变了多少？

```sh
moon run cmd/argo --target js -- --atlas GSW-C --depths=10,500,2000 D5900400_001.nc D5900400_010.nc
```

用 `--compare` 比较 10–2,000 m 间的 13 个默认深度，或用 `--depths` 指定最多 64 个不同深度（米）。[配对](changes/compare.mbt)仅限同一浮标、同一方向的主剖面，每批最多 64 条主剖面。同一周期出现两个候选主剖面时会报错。每条 `pair` 给出时间质量码、两次采样的球面距离、混合层深度差和热含量差。

`delta` 按后周期减前周期给出五项海水性质的差值。`method_a` 和 `method_b` 标明实测层位（`sample`）、线性插值（`linear`）、中间缺层或间隔超过 100 m（`gap`）、超出覆盖（`outside`）。任一侧缺测，五项差值均为 `null`。

示例中两次观测相距约 37.75 km。10 m 处保守温度升高约 3.79 °C，声速增加约 11.15 m/s，2,000 m 超出观测范围。两次时间均为估算值，差值也包含采样位置变化的影响。

### 在浏览器本地计算

在仓库根目录执行 `moon build browser/engine --target js --release`。把 [剖面模块](browser/argo.mjs)、[目录模块](browser/catalog.mjs)、[分块缓存](browser/cache.mjs)、[时序与地形模块](browser/environment.mjs)、[地球几何模块](browser/surface.mjs)、[水文模块](browser/hydro.mjs)、[联合分析模块](browser/study.mjs)、[Worker](browser/worker.mjs) 和构建出的 `_build/js/release/build/browser/engine/engine.js` 按原目录结构放在同一站点，使用 HTTPS 或本机安全上下文。观测文件与两份头文件直接使用本地 `File` 对象，计算过程不会发出数据请求。

```js
import { analyze } from "./browser/argo.mjs";

const profiles = await analyze({ files });
const rows = await analyze({
  files, atlas: { grid, boundaries }, levels: true, compare: true
});
```

`files` 是文件数组，`grid` 和 `boundaries` 分别对应上述两份头文件。也可传入 Blob、ArrayBuffer 或 Uint8Array。浏览器每批观测文件合计最多 64 MiB。只需质控时可省略数表。用 `depths: [10, 500, 2000]` 选择比较深度。返回值为与命令行逐行对应的对象数组。

计算量较大时使用模块 Worker。向它发送相同参数并附带请求编号 `id`，从 `message` 事件的 `data` 中读取 `{ id, ok, rows }` 或 `{ id, ok, error }`。处理完最后一个请求后调用 `worker.terminate()`。

```js
const worker = new Worker(new URL("./browser/worker.mjs", import.meta.url), { type: "module" });
worker.onmessage = ({ data }) => console.log(data.ok ? data.rows : data.error);
worker.postMessage({ id: 1, files, atlas: { grid, boundaries }, compare: true });
```

同一个 Worker 也能查询本地目录。将 `index` 设为普通文本或 gzip 格式的 File 或 Blob。选项与 `cmd/catalog` 同名，省略开头的两个短横线。

```js
import { search } from "./browser/catalog.mjs";

const options = { box: "-135,-34,-132,-31", wmo: "5900400", limit: 100 };
const [counts, ...entries] = await search({ index, options });
// 需要在后台查询时，改用前面创建的 Worker
worker.postMessage({ id: 2, index, options });
```

多次检索可从同一模块导入 `buildGrid`，用 `const catalog = await buildGrid(index)` 建立索引，再调用 `catalog.query(options)`。Worker 按请求顺序处理 `grid: "build"`（附 `index`，返回 `total`、`unlocated` 和 `counts`）、`grid: "query"`（附 `options`）和 `grid: "clear"`（释放索引）。每个 Worker 保存一份索引，新目录通过完整校验后才替换旧目录。

运行全部浏览器模块测试需先构建常规引擎和两个批处理后端。以下命令使用 Node.js 24。

```sh
moon build browser/engine --target js --release
moon build bulk --target js --release
moon build bulk --target wasm-gc --release
node --test browser/*.test.mjs
```

需要跨会话查询时可将目录建成分块文件。下例返回可保存的 Blob，再次使用时把已保存的文件传给 `openCache`。也可调用 `await buildCache(index, writableStream)` 顺序写入临时目标，成功后自动关闭，失败时应丢弃该目标。

```js
import { buildCache, openCache } from "./browser/cache.mjs";
const fileCache = await buildCache(index);
const cached = await openCache(fileCache);
const rows = await cached.query({wmo: "5900400", start: "2000-01-01"});
```

缓存可按浮标号、位置、观测时间和更新时间跳过无关块，仍逐行核实所有筛选条件。`scanned` 只计入候选行。打开时检查长度和目录，按需读取的块在查询时校验。无筛选的 `query({limit: 0})` 会遍历全部块。校验用于发现意外损坏，请保留可信的原目录。缓存文件上限为 2 GiB 减一字节。仅按方向等条件全表检索时，直接流式扫描更合适。

Worker 支持 `cache: "build"`（附 index，返回 rows[0].file）、`"open"`（附 file）、`"query"`（附 options）和 `"clear"`。构建本身不替换当前打开的文件。

时序和地形也可在本地计算，文件格式与下文的命令行一致。两个方法都返回记录数组。示例中的 `station` 是解压后的气象表，`file`、`coast`、`etopo` 分别是剖面、海岸线和地形采样文件，后两项可省略。

```js
import { analyzeSeries, checkTerrain } from "./browser/environment.mjs";

const waves = await analyzeSeries({series: "waves", files: [station], detail: true});
const [location] = await checkTerrain({file, coast, etopo});
worker.postMessage({id: 3, series: "tides", files: [observed, forecast]});
worker.postMessage({id: 4, terrain: {file, coast, etopo}});
```

### 从目录复算一条断面

[联合分析](browser/study.mjs)把选站条件、文件顺序和计算参数放进第一行 `study`，随后输出质控、温盐物性、声线、地心坐标和各站定深值。每个文件只解码一次。以下示例用目录返回的相对路径和对应的本地文件对象，`atlas` 同上。

```js
import { study } from "./browser/study.mjs";
const [manifest, ...results] = await study({
  index, options: {box: "7,78,10,79", start: "2021-07-16", end: "2021-07-17"},
  sources: [{path: entryA.file, file: fileA}, {path: entryB.file, file: fileB}],
  section: [10, 50, 200, 700], bearing: 42, atlas,
  science: {topM: 10, bottomM: 700, angleDeg: 2}
});
```

也可用 `cacheFile` 代替 `index`，或向模块 Worker 发送 `{id, study: request}`。查询不能带 `track` 或 `limit`，超过 4096 条命中请缩小范围。按断面方向提供 2–32 个不同路径，每个路径必须唯一命中。逐一核对主剖面的浮标号、周期、方向、延时模式、观测时间（容差 1 秒）和位置（经纬度各 0.0005°，处理跨日界线的经度）。任何一站不符即拒绝整批。

`stations` 按输入顺序记录目录条目和文件字节的 SHA-256，图集记录换行规范化后的摘要。重算时可据此核对实际输入。目录只提供元数据，无法证明本地文件来自哪次修订。默认保留逐层输出，可设 `levels: false` 省略明细。声线参数默认取 10–1000 米、2°，方位角和断面深度须显式给出。

### 多批剖面复用同一份图集

```js
import { openAtlas } from "./browser/argo.mjs";
const session = await openAtlas({ grid, boundaries });
try {
  for (const files of batches) {
    const rows = await session.analyze({ files, depths: [10, 100], compare: true });
    console.log(rows.length);
  }
} finally {
  session.close();
}
```

`openAtlas` 在安全上下文中校验两份本地图集头文件并解析一次。会话持有解析结果，后续各批仍逐一校验剖面和参数。会话中的 `analyze` 沿用原有选项，无须再传 `atlas`。关闭后不能启动新批次，已开始的批次可完成。普通 `analyze` 和 `analyzeHydro` 不会自动使用会话中的图集。

Worker 可以按顺序发送 `{id, atlasSession: "open", atlas: {grid, boundaries}}`、`{id, atlasSession: "analyze", files, compare: true}` 和 `{id, atlasSession: "clear"}`。每个 Worker 保留一个会话。新图集校验或解析失败时，原会话仍可用。

### 多线程批量计算海水物性

在工程根目录构建两个后端，再运行 Node.js 测试。浏览器需以同源方式提供 browser 和两个构建目录，支持模块 Worker，执行 Wasm 后端还需支持 WebAssembly GC。

~~~sh
moon build bulk --target js --release
moon build bulk --target wasm-gc --release
node --test browser/bulk.test.mjs
~~~

~~~js
import { evaluateBatch, fields } from "./browser/bulk.mjs";
const data = Float64Array.of(35, 16, 0, 35, 38, 20, 1200, 33);
const values = await evaluateBatch(data, { backend: "checked", workers: 2, chunkRows: 1 });
const first = Object.fromEntries(fields.map((key, j) => [key, values[j]]));
~~~

输入和返回值均为按行排列的 Float64Array。输入每行依次为绝对盐度 SA（g/kg）、ITS-90 原位温度（°C）、海压（dbar）和纬度（°）。输入需事先完成质控和绝对盐度换算。输出按原顺序逐行返回保守温度（°C）、原位密度（kg/m³）、位密度异常 σ₀（kg/m³）、声速（m/s）、热膨胀系数（1/K）、盐收缩系数（kg/g）及深度（m）。沿用标量算法的有效范围与近似条件。

backend 默认 wasm-gc，也可选 js。checked 在每个分块内用两个后端逐值核对，绝对差不超过 10⁻¹² × max(1, |a|, |b|) 时返回 Wasm 结果。后端一致性不能代替独立的物理参考。

每次调用接受 1–262144 行非共享输入，最多 2048 块。workers 为 1–4，默认 2。chunkRows 为 1–4096，默认 1024。每个 Worker 一次处理一个分块，每个后端实例预留 224 KiB 数值工作区。调用方的输入缓冲区不会被转移。任一分块失败或超时，整批拒绝返回并释放 Worker。错误中的行号从 0 开始。可用选项 signal 传入 AbortSignal 取消本次调用。

## 核对观测位置、海岸与水深

```sh
moon run cmd/terrain --target js -- profile.nc
moon run cmd/terrain --target js -- profile.nc --coast=coastline.shp --etopo=samples.json
```

[地形核查](terrain/profile.mbt)每次读一份 Argo 文件，要求主剖面定位 QC 为 1，合并同位置的合格层。仅给观测文件时也会输出最深观测和 `etopo1_request`，后者是原位置与周围九格的采样参数，跨极点时为空。程序不联网。

两个附加文件可分别使用。海岸为解压后的二维 PolyLine Shapefile，须事先确认坐标是经度、纬度（度）。距离是到所给折线的球面最短距离，简化线和漏岛会影响结果。地形为按上述参数从 ETOPO1 获取的最近邻 getSamples 响应。请核对来源图层和缺测码，程序检查采样位置、分辨率及中心值。

九格全在海平面以下时，`margin_m` 是九格最浅水深减去最深观测深度，正值标记 `above_all_nine`，零或负值标记 `check` 供复核。其余情况区分缺合格层、混合格和全干格。该余量受地形分辨率和定位影响，不能作为实际离底距离或剔除观测的依据。

### 球面分块与射线拾取

[地形几何](surface/request.mbt)使用与声线一致的地心坐标。经纬网第 0 级有 4×2 个瓦片，向东和向北编号，每升一级每个瓦片分成四块，最高 16 级。`tile` 返回所在瓦片、边界、父子及邻块。射线从 `origin_m` 出发，`direction` 为地心坐标系中的方向向量。未命中时 `hit` 为空。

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

## 比较两处相同深度的海水

```sh
moon run cmd/profile -- --depths=10,500,1000,1800
```

[定深查询](seawater/section.mbt)先用各层的绝对盐度、保守温度和海压计算原位密度、声速和位密度异常 σ₀，再对温盐及这三项物性按深度分别做线性插值。输出区分采样层（sample）、相邻层插值（linear）、缺口（gap）和超出观测范围（outside coverage）。例如 1,800 m 在北大西洋剖面内，南太平洋剖面没有覆盖这个深度。

### 换成自己的剖面

```sh
moon run cmd/profile -- --cast="-150,45|0,0,35,14|1,20,35,13|3,40,35,10" --depths=10,30
```

第一组是经度和纬度，之后每组依次为原始层号、海压（dbar）、绝对盐度（g/kg）和保守温度（°C）。传入一条已质控的剖面时，程序只分析这条输入。请保留层号缺口，按海压递增排列。上例在 10 m 可以插值，在 30 m 因缺第 2 层显示 gap。长序列可直接用 MoonBit 的 [Section::new](seawater/section.mbt) 传入采样数组。

## 自选水层与相对地转流

```sh
moon run cmd/hydro --target js -- --atlas GSW-C --window=20,150,15,0.075 first.nc later.nc
moon run cmd/hydro --target js -- --atlas GSW-C --flow=700,10,50,100,300,700 station-a.nc station-b.nc
```

[水柱诊断](hydro/budget.mbt)用 `--window` 指定积分上下界、混合层参考深度（均为米）及 σ₀ 增量（kg/m³），默认值为 `10,700,10,0.03`。`budget` 按剖面给出相对 0 °C 保守温度的热含量（J/m²）和混合层深度，`budget_change` 比较同浮标同方向的主剖面。覆盖不足或跨缺口时保留空值。

[相对地转流](hydro/flow.mbt)用 `--flow` 指定参考海压和 1–64 个目标海压（dbar）。按文件顺序从 A 指向 B，`left_relative_m_s` 表示相对参考层、垂直于连线的速度分量，向左为正。参考层的零值只定义相对基准。沿线分量和绝对流速均未知。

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

输入上下边界深度（米）和模态数量（1–8）。每条主剖面的 `internal_waves` 采用相邻原始层的 [TEOS-10 浮力频率平方](https://www.teos-10.org/pubs/gsw/html/gsw_Nsquared.html)。在传统旋转、线性分层模型下，仅考虑 N > |f| 时的超惯性波，局地传播的[角频率范围](https://mseas.mit.edu/Research/Straits/PDF/oceanography_18.4_robertson_ffield.pdf#page=3)为 |f| < ω < N。全窗口共有范围的两端见 `common_lower_rad_s` 和 `common_upper_rad_s`，无交集则为空。该范围不代表实测波谱。

[模态求解](modes/vertical.mbt)采用[静水、Boussinesq 刚盖近似](https://doi.org/10.1175/JPO-D-14-0002.1)，各层 N² 取常数，界面处位移和导数连续。窗口两端位移为零，逐阶给出长波特征速度（m/s）和 65 个等距的相对位移，最大采样绝对值归一为 1。窗口边界由用户指定，不能直接解释为全水深模态。采样不足可能影响高阶解。缺测、跨层超过 100 米或 N² 非正时不补值，模态为空。厚度小于 1 微米或正的 N² 超出 10⁻¹⁴–1 s⁻² 时，求解器返回 `unresolved`。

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

## 声线会在观测范围内折返吗？

```sh
moon run cmd/profile -- --near=-133,-32,100 --angle 3
moon run cmd/profile -- --near=-133,-32,100 --angle 5
```

[斜向声线](acoustics/rays.mbt)从最低采样声速层出发，起始角相对水平面，范围 0.1°–10°。假设海水静止、水平分层，声速在相邻层间线性变化。南太平洋示例中，3° 声线在约 839 m 和 1,556 m 处折返，一个周期水平前进 46.79 km，耗时 31.53 s。5° 向下分支到观测底端仍未折返，程序不推算完整周期。上述 `rays` 计算未模拟反射或衰减。

给 `cmd/argo` 增加 `--atlas GSW-C --bearing=90`，或向浏览器的 `analyze` 传入 `atlas` 和 `bearing: 90`，即可沿正东方向投影。方位角从正北顺时针量取，范围 0–360°，与声线相对水平面的倾角分开指定。此选项自动启用声学分析，也可配合 `--path` 使用。

`profile3d.levels` 逐层提供原层号、真实深度、地心坐标、温盐、密度与声速。`connected_to_previous` 为假时应断开曲线。有声线解时，`ray3d` 给出两支的顶点、水平距离、累计秒数和终止状态。`cycle` 是浮标周期，`ray_cycle` 只在两支都转向时给出声线周期。

[球面坐标与轨迹](globe/track.mbt)将实测剖面和声线沿指定方位映射到半径 6,371 km 的球体。地心坐标以米为单位，X 轴指向赤道零度经线，Y 轴指向赤道东经 90°，Z 轴指向北极。深度向内为正。映射保留声线的平面解、时间和停止原因，未计入地球曲率对传播的影响。

### 声线首次接触海底的位置和反射方向

```sh
moon run cmd/bottom --target js -- docs/argo-5900400.csv "--bed=0,1300|5000,1100" --angle=3
```

[海底约束声线](acoustics/bottom.mbt)的 MoonBit 入口为 `@acoustics.trace_bottom(samples, angle_deg, bed)`。命令行读取一条声速剖面，可用现有示例表，或表头为 `level,depth_m,speed_m_s` 的 CSV。请保留原始层号。沿选定方位，依次提供距声源的水平距离和水深，均以米计，水深向下为正。也可用 `--bed-file=bed.csv` 代替 `--bed`，表头为 `range_m,depth_m`。示例把实测声速与假设斜坡配对，下支水平前进约 1,147 米后在约 1,254 米深处触底。

两支分别追踪至首次接触、首次转向、临界采样点或覆盖终点。输出水平距离、水深和累计秒数。规则接触给出入射和镜面反射方向，以水平前进方向为 0°，向下为正，绝对值大于 90° 表示朝后。与海底相切或遇到坡度突变的折点时，反射方向留空。该局地平面模型假定声速只随深度变化，沿程海底分段线性，未模拟反射后的传播、散射和损耗。

海底测点距离须递增，范围 0–100 千米，间距至少 1 毫米。缺少零点、水深为 `NA`、间距超过 5 千米或海底资料用尽时，`bottom_coverage` 标出覆盖终点。声速剖面仍受原始层号及 100 米间距限制。地形分辨率和地球曲率可能改变结果，距离上限不保证精度。

### 等声速平底海域的多径和垂向覆盖

```sh
moon run cmd/multipath --target js -- --channel=100,30,1000,1500 --depths=10,30,70 --fan=-12,12 --reflections=4 --loss=0.5,1,3 --limit-db=67
```

[多径计算](acoustics/multipath.mbt)用镜像法枚举平行海面和海底间的镜面反射。示例中水深 100 m，声源深 30 m，接收器水平距离 1,000 m，声速恒定为 1,500 m/s。接收深度为 10、30、70 m。出射角以水平为零，向下为正，范围含端点。最多反射 4 次。首行给出模型参数，此后每行对应一个深度。`arrivals` 依传播时间排序，`image` 为 0 时直达，负值先到海面，正值先到海底，绝对值为反射次数。`contacts` 记录每个触点的水平距离、水深及累计传播时间。

`--loss` 依次给定吸收系数（0–1,000 dB/km）、每次海面损失和海底损失（各 0–120 dB）。每条路径按[球面扩展与吸收近似](https://dosits.org/science/advanced-topics/propagation-modeling/)计入以 1 m 为参考的扩展损失 `20 log10(路长米数)`，再加沿程吸收和逐次反射损失。系数需按频率和环境自行选取。示例仅演示假设参数，未考虑折射、相位干涉、散射、衍射或地球曲率，单条路径的损失无法代表总声场。

`--limit-db` 是可选的单路径损失上限。`in_fan` 表示至少一条路径符合角度和损失条件。`outside_fan` 表示在给定出射角内没有几何路径，`above_limit` 表示所有可达路径均超出损失上限。若尚不能排除更高阶路径且未找到合格路径，返回 `order_limit`。`higher_orders_possible` 提示反射次数是否可能限制结果。最小损失 `best_loss_db` 与首末到达时差 `spread_s` 只统计列出的路径。覆盖空缺可用于筛查，不能据此确认实际海洋声影区。

水深范围为 1–12,000 m，声源和接收器距上下边界均须至少 1 mm。接收深度须严格递增，每次 1–64 个。水平距离为 1–100,000 m，声速为 1,200–1,900 m/s，出射角为 −90° 至 90°，反射次数上限为 0–16。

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

[时序分析](series/series.mbt)读取解压后的 UTF-8 文件，每份最多 8 MiB。默认输出一行 JSON 摘要，`--detail` 在其后附逐条记录。程序校验所需字段，未参与计算的气象数据不作质量判定。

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

[计算函数](waves/dispersion.mbt)求解有限水深的[线性波色散关系](https://coastalwiki.org/wiki/Shallow-water_wave_theory)，假设波浪垂直于等深线传播，海底缓变，无流、无耗散、无反射。密度取 1,025 kg/m³，重力加速度取 9.80665 m/s²。局部波高超过水深的 10% 或波长的 5% 时输出 NA。[测试](waves/dispersion_wbtest.mbt)覆盖深浅水极限和能量通量守恒。此模型未模拟破碎或实际海况。

## 用前 60 天水位预测下一天

```sh
moon run cmd/tides -- --hours 24 --residual 0.08
```

[七分潮拟合](tides/harmonic.mbt)使用合成逐小时水位，最后 24 小时留作检验。输出 CSV 逐时列出水位、预测及误差，末行汇总偏差、平均绝对误差和均方根误差。将 `--residual` 设为 0 可以去掉模型之外的 73 小时周期扰动，设为 0.08 则加入振幅 8 cm 的扰动。`--hours` 可取 1–168。

使用自己的水位序列时，向 `fit` 传入同一时间原点和高程基准的观测，以小时和米为单位。保留缺测造成的时间间隔。模型未做天文和气象订正，仅供方法验证，不能用于航行或预警。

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
