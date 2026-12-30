# 浏览器计算与批处理

[返回模块地图](../README.md#模块地图) · [在线体验](https://castiel-io.github.io/open-ocean-science-platform/) · [构建离线工作台](../browser/platform/README.md#构建单页)

示例以仓库根目录为相对路径起点。输入均由调用方提供。图集与观测文件的准备方法见 [Argo 文件指南](argo.md#从温盐压观测计算海水性质)。

## 工作台文件与全球网格

[三维工作台](../browser/platform/README.md#在线使用)用手写 JavaScript 预处理部分 NetCDF-4/HDF5 文件，再将兼容的 Argo 记录交给 MoonBit 内核。[计算分工](validation.md#计算分工)。以下兼容范围仅适用于工作台。直接调用 `browser/argo.mjs`、模块 Worker 或 `cmd/argo` 读取 Argo 核心剖面时，仍需 CDF-1 或 CDF-2。

| 「文件 → 导入数据」中的选项 | 输入要求与结果 |
|---|---|
| BGC-Argo 水下光照 | 在[海水透光](../browser/platform/README.md#实测光照与叶绿素)选择巴芬湾或地中海。通过「光照与叶绿素 · NetCDF」打开一份含延时校正 PAR 的 SD 文件，查看[真光层、光衰减和叶绿素最大值](optics.md#实测光照与叶绿素)，导出 `lightProfile`。 |
| BGC-Argo 溶解氧与叶绿素 | [实测溶解氧](../browser/platform/README.md#实测溶解氧)接受一份含 DOXY 的 SD 剖面，或同时选择同一浮标、同一方向的两份不同周期文件，导出 [`oxygenCycles` 对照结果](oxygen.md#同一浮标跨周期比较)。CDF-1、CDF-2 或兼容的 NetCDF-4。原文件合计最多 64 MiB，送入读取器的经典格式文件每份最多 16 MiB。调整模式按参数名匹配，温盐可使用数据中心插值，氧和压力仅用 QC 1。单份文件中有同层的延时模式 CHLA 时，自动分析[叶绿素与垂向生态结构](oxygen.md#叶绿素与垂向生态结构)。导出的 `oxygenProfile.coverage` 按连续段保留[跃层与最低氧的相对位置](oxygen.md#跃层与最低氧的相对位置)。 |
| Argo 核心剖面 | 每批 1–32 份，原文件合计不超过 64 MiB。兼容的 NetCDF-4 文件须在根组提供 Argo 3.1 核心字段、维度标尺、填充值、温盐压调整值及其误差和质量码。工作台将所需字段转为 CDF-1，按原始层号质控。送入内核的文件每份不超过 16 MiB，合计不超过 64 MiB。 |
| NetCDF 变量与单位 | 每次一份。CDF-1/2 支持 16 MiB 以内的一维或二维数值变量，最多 262,144 个元素。NetCDF-4/HDF5 文件上限 64 MiB，单个数值变量最多 1,048,576 个元素。高维数组保留末维作列，前几维按文件顺序展开为行。这里不执行 Argo 质控。 |

[HDF5 读取器](../browser/platform/src/hdf.js)只读，支持部分紧凑、连续和分块布局，可处理 Deflate、Shuffle 和 Fletcher32。要求地址与长度字段均为 64 位。外部链接、虚拟数据集和依赖其他过滤器的分块不在支持范围内。普通变量可按缺测标记、有效范围、`scale_factor` 与 `add_offset` 解码。Argo 核心字段不接受这些打包系数，也不接受 `_Unsigned` 或 `missing_value`。

在「NetCDF 变量与单位」选中符合以下条件的 NetCDF-4/HDF5 变量后，工作台自动回到地球视角。更改「第几行」会移动高亮纬线，越过当前层的末行时切到下一层。

- 变量有单位和有效数值，最后两维依次为 `lat` 或 `latitude`、`lon` 或 `longitude`，各有同名的一维坐标变量。坐标单位可用 `degrees_north`、`degrees_east`。
- 纬度 2–2,048 点，经度 4–2,048 点。两轴等间距且无缺测，可正序或倒序。纬度从极点到极点，或两端各距极点半个网格。经度覆盖一周且不重复首尾点。

例如，形状为 `12 × 180 × 360` 的月平均海温数组，每 180 行对应一个月，第 181 行是第二个月的第一条纬线。[热图](../browser/platform/src/geo-grid.js)各层共用色标，缺测格保留背景。未通过[网格检查](../browser/platform/src/grid-worker.js)的可读变量仍可逐行查看和导出。

## 在浏览器本地计算

在仓库根目录执行 `moon build browser/engine --target js --release`。把 [剖面模块](../browser/argo.mjs)、[目录模块](../browser/catalog.mjs)、[分块缓存](../browser/cache.mjs)、[时序与地形模块](../browser/environment.mjs)、[地球几何模块](../browser/surface.mjs)、[水文模块](../browser/hydro.mjs)、[联合分析模块](../browser/study.mjs)、[重放模块](../browser/workflow.mjs)、[Worker](../browser/worker.mjs) 和构建出的 `_build/js/release/build/browser/engine/engine.js` 按原目录结构放在同一站点，使用 HTTPS 或本机安全上下文。观测文件与两份头文件直接使用本地 `File` 对象，计算过程不会发出数据请求。

```js
import { analyze } from "./browser/argo.mjs";

const profiles = await analyze({ files });
const rows = await analyze({
  files, atlas: { grid, boundaries }, levels: true, compare: true
});
```

`files` 是文件数组，`grid` 和 `boundaries` 分别对应 `gsw_saar_data.h` 和 `gsw_internal_const.h`。也可传入 Blob、ArrayBuffer 或 Uint8Array。浏览器每批观测文件合计最多 64 MiB。只需质控时可省略数表。用 `depths: [10, 500, 2000]` 选择比较深度。返回值为与命令行逐行对应的对象数组。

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

时序和地形也可在本地计算，文件格式见[时序](series.md)和[地形](globe.md)指南。两个方法都返回记录数组。示例中的 `station` 是解压后的气象表，`file`、`coast`、`etopo` 分别是剖面、海岸线和地形采样文件，后两项可省略。

```js
import { analyzeSeries, checkTerrain } from "./browser/environment.mjs";

const waves = await analyzeSeries({series: "waves", files: [station], detail: true});
const [location] = await checkTerrain({file, coast, etopo});
worker.postMessage({id: 3, series: "tides", files: [observed, forecast]});
worker.postMessage({id: 4, terrain: {file, coast, etopo}});
```

## 从目录复算一条断面

[联合分析](../browser/study.mjs)把选站条件、文件顺序和计算参数放进第一行 `study`，随后输出质控、温盐物性、声线、地心坐标和各站定深值。每个文件只解码一次。以下示例用目录返回的相对路径和对应的本地文件对象，图集使用前面准备的 `grid` 与 `boundaries`。

```js
import { study } from "./browser/study.mjs";
const atlas = {grid, boundaries};
const [manifest, ...results] = await study({
  index, options: {box: "7,78,10,79", start: "2021-07-16", end: "2021-07-17"},
  sources: [{path: entryA.file, file: fileA}, {path: entryB.file, file: fileB}],
  section: [10, 50, 200, 700], bearing: 42, atlas,
  science: {topM: 10, bottomM: 700, angleDeg: 2}
});
```

也可用 `cacheFile` 代替 `index`，或向模块 Worker 发送 `{id, study: request}`。查询不能带 `track` 或 `limit`，超过 4096 条命中请缩小范围。按断面方向提供 2–32 个不同路径，每个路径必须唯一命中。逐一核对主剖面的浮标号、周期、方向、延时模式、观测时间（容差 1 秒）和位置（经纬度各 0.0005°，处理跨日界线的经度）。任何一站不符即拒绝整批。

`stations` 按输入顺序记录目录条目和文件字节的 SHA-256，图集记录换行规范化后的摘要。重算时可据此核对实际输入。目录只提供元数据，无法证明本地文件来自哪次修订。默认保留逐层输出，可设 `levels: false` 省略明细。声线参数默认取 10–1000 米、2°，方位角和断面深度须显式给出。

工作台的[联合分析](../browser/platform/README.md#联合分析)还会按浮标号、周期、采样方向和剖面序号关联同批结果，在完整导出中增加 `combined.stations`。从 10 m 向下，σ₀ 首次比 10 m 处高出 0.03 kg/m³ 的深度为混合层底。以此为界，分别拆分 10–700 m 热含量和指定垂直声程的测距偏差。两项独立检查覆盖范围，跨过缺层或层距超过 100 m 时不积分。若无法确定混合层底，保留能算出的总量，分项为空。

这份汇总由工作台生成，`study()` 返回值和断面快照格式不变。通过工作台导入 NetCDF-4 剖面时，快照校验的是转换后交给内核的 CDF-1 字节。回放应使用同一批文件和相同的转换方式。

## 多批剖面复用同一份图集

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

## 多线程批量计算海水物性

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

### 多批计算复用 Worker

同一后端连续处理多批海水观测时，用 [createBatchPool](../browser/bulk.mjs) 按需启动 Worker。首次计算加载模块，后续批次复用同一组线程和计算实例。单次任务仍可用 `evaluateBatch`。

~~~js
import { createBatchPool } from "./browser/bulk.mjs";
const pool = createBatchPool({
  backend: "checked", workers: 2, chunkRows: 256,
  maxJobs: 4, maxRows: 32768
});
try {
  const inputs = [Float64Array.of(35, 16, 0, 35), Float64Array.of(38, 20, 1200, 33)];
  const results = await Promise.all(inputs.map(data => pool.evaluate(data)));
  console.log(results, pool.stats());
} finally {
  await pool.close();
}
~~~

`maxJobs` 限制排队和计算中的总批数（1–32，默认 8），`maxRows` 限制这些批次的合计行数（1–262144，默认 262144）。超限时在复制输入前拒绝新批次。每行的输入快照与结果共占 88 字节，另需计入线程工作区、在途分块和调用方持有的数组。同一批的输出保持行序，批次间按分块轮转，完成顺序可不同。`stats()` 可查看当前批数、总行数、线程数和已派发的分块数。

用 `pool.evaluate(data, { signal })` 取消单批。数据不合法或取消只影响该批，已派发的分块仍可能运行到结束，迟到的结果会被丢弃。初始化、通信或后端校验失败，以及启动或单块超过 60 秒，都会关闭整个池。正常收尾时先等待各批结果，再调用 `await pool.close()`。提前关闭会取消未完成批次并终止 Worker，重复关闭可安全等待同一次释放。

## 保存、重放和比较断面

在[联合分析](#从目录复算一条断面)中保留 `study(request)` 的完整返回数组。下面的 `files` 按原来的站点顺序提供，`index` 和 `atlas` 仍由调用方选择。

```js
import { saveStudy, replayStudy, compareStudies } from "./browser/workflow.mjs";

const files = [fileA, fileB];
const snapshot = saveStudy([manifest, ...results]);
const file = new Blob([snapshot], {type: "application/json"});
const restored = await replayStudy({snapshot: await file.text(), index, atlas, files});
const comparison = compareStudies([manifest, ...results], restored);
```

保存的是版本化 JSON 字符串，包含检索条件、站序、目录条目、输入摘要、分析参数及断面结果。上限为 2,097,152 个 UTF-16 码元。保留原始数据和图集，快照不含原始文件。可把 `index` 改为 `cacheFile`，或给模块 Worker 发送 `{id, replay: request}`。需同时提供 [workflow.mjs](../browser/workflow.mjs)。

重放重新执行检索与计算，检查命中总数、选中条目的修订时间及元数据、观测和图集摘要。断面数值允许 10⁻¹² × max(1, |a|, |b|) 的差异，其余字段需要一致。检查范围只覆盖快照记录的输入和结果，不能证明文件来源。声线、质控和逐层物性按原参数重新生成。

比较时把第二个参数换成另一次完整分析。两次须使用相同图集和同一组浮标及方向，每次每个浮标方向只保留一个周期。按浮标号和方向配对，允许站序改变。仅比较精确共有深度，`delta` 为第二次减第一次的五项物性差值。缺测时保留双方的取值方式，差值为空。浮标可能移动，解读变化时请同时查看两次位置和带符号的时间差。

### 离线复核

两组双站断面分别输出 417 和 2,015 行。将快照写入 IndexedDB 后在离线 Edge 中读回，分别用原目录和缓存重放，结果与同一浏览器首次计算的 JSON 逐字节相同。与 Node.js 比对的 45,750 个数值中，104 个经纬度或地心坐标有末位差异，最大角度差小于 1.5 × 10⁻¹⁴°，各坐标分量最大差小于 2.6 × 10⁻⁹ m。跨运行环境比较时应使用数值容差。
