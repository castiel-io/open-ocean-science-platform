# Measuring Tethys on Node.js · Tethys 本地计时

The [measurement command](measure_ocean.mjs) compares the same MoonBit routines under different calling patterns. Run it from a trusted source checkout with Node.js 24 and MoonBit 1.0.0-rc3. It uses Node built-ins, up to two simultaneous Workers and local release builds. No npm setup or network connection is needed for the default run.

在可信源码的仓库根目录执行。使用 Node.js 24、MoonBit 1.0.0-rc3 和 Node 内置模块，最多同时启动两个 Worker。默认使用合成数据，可离线执行。以下构建命令会在仓库的 `_build` 目录生成所需文件。

```sh
moon build browser/engine --target js --release --frozen -j 2
moon build bulk --target js --release --frozen -j 2
moon build bulk --target wasm-gc --release --frozen -j 2
node --test --test-concurrency=1 scripts/measure_ocean.test.mjs
node scripts/measure_ocean.mjs --quick
node scripts/measure_ocean.mjs --index browser/platform/data/tracks.txt
```

Use `--quick` to check the setup. Omit it for measurements. The last command adds the [public track index](../browser/platform/data/tracks.txt) to the synthetic catalog. It contains 2,458 records. The first float has 116 records, the first position has 17 records within 100 km, and five records have descending direction.

`--quick` 只检查运行环境。正式计时请省略该参数。最后一条命令会额外读取[公开轨迹索引](../browser/platform/data/tracks.txt)。可核对四个计数，全部记录 2,458 条，首个浮标 116 条，首条记录位置周围 100 公里内 17 条，下降剖面 5 条。

## Pinned observations · 固定观测样本

If the data are already present, run the last command directly. The first two commands are optional **online preparation**, separate from timing. The first requires Python and a C compiler for the [independent GSW-C comparison](../docs/validation.md). The second prepares the [platform data and demo](../browser/platform/README.md), including files beyond the three stations used here. Verify the expected version if an upstream file changes.

已备妥样本时直接执行最后一条。前两条是可选的**联网准备步骤**，耗时不计入结果。第一条需要 Python 和 C 编译器，用于[独立的 GSW-C 数值验证](../docs/validation.md)。第二条准备[平台演示及全部输入](../browser/platform/README.md)，获取的文件多于三站断面所需数量。上游文件更新后如摘要不符，请核对原版本。

```sh
python scripts/verify_science.py --download
node browser/platform/build.mjs --download
node scripts/measure_ocean.mjs --science --transect --index browser/platform/data/tracks.txt
```

- `--science` uses nine files from [verify_science.py](verify_science.py) in `_build/science`. Use `--cache DIR` to change that directory. Their names and SHA-256 values are checked against the public manifests and a combined digest. The selected 14 profiles and 1,734 levels must match the identity, coordinates and measurements verified by the Python script. The four input columns are absolute salinity, in-situ temperature, pressure and latitude. Five output columns overlap with the profile API.
- `--transect` reads `D6902746_001.nc`, `D6902757_001.nc` and `D6902771_001.nc` from `_build/platform/inputs` or `--platform DIR`. Both data modes require `gsw_saar_data.h` and `gsw_internal_const.h` in the respective directory. Use either option independently or combine them.
- `--index FILE` reads a plain or gzip Argo core index, up to 512 MiB on disk and expanded. Budget additional memory for the expanded input, grid, cache and revisions. Use two distinct initial paths with unique records and an editable first revision. The test reserves a `fixture` path with cycle 99999 for the first float. Changes stay in memory. Disk reads and decompression finish before timing.

- `--science` 默认从 `_build/science` 读取与 [verify_science.py](verify_science.py) 相同的九份观测，可用 `--cache DIR` 指定目录。程序核对清单、文件摘要和合并摘要，按原验证程序的打包规则检查 14 条剖面、1,734 层的身份、坐标及观测值。批量输入依次为绝对盐度、原位温度、海压和纬度，另与剖面接口核对五个共有输出字段。
- `--transect` 从 `_build/platform/inputs` 或 `--platform DIR` 读取上述三个北大西洋站点。两个选项可单独使用，各自的目录都需包含上述两份 GSW-C 头文件。
- `--index FILE` 支持纯文本或 gzip 的 Argo 核心索引。原文件和解压后各限 512 MiB，还需为网格、缓存和新旧版本预留内存。前两条路径应互异且各自唯一，首条应可更新。工具为首个浮标保留 `fixture` 目录下第 99999 周期的插入路径。全部编辑都在内存中完成。磁盘读取和解压在计时前结束。

## Reading the results

The command emits a single JSON object after all checks pass. An error returns status 1 and a short stage description on stderr. No data file, directory name, host name, user name, raw observation or patch is printed. The summary includes data fingerprints and counts, so review it before sharing a private dataset's results. `toolSha256` hashes the five normalized script digests in order (`ocean`, `common`, `water`, `profiles`, `catalog`). Each digest uses LF line endings and the hex strings are joined with LF. Release hashes cover the compiled bytes.

The timer uses `performance.now()` in milliseconds. The median averages the central pair for even samples. The 10th and 95th percentiles select rank `ceil(q × n)`, starting at one. With fewer than 20 samples p95 is the maximum. First calls have their own fields. Repetition counts describe one run. The operating system file cache is left intact. Use the same inputs and builds on a quiet machine and repeat the whole command before comparing timings.

| Section | What is timed and checked |
| --- | --- |
| [Water](measure_water.mjs) | The default matrix has 2,048 synthetic rows. Six fresh processes alternate which backend loads first. Each reports module loading, the first solve, then 64 warmup batches per backend. Sixteen rounds alternate JS–Wasm–Wasm–JS with the reverse order. Each block averages 16 batches, yielding 192 block means and 3,072 measured batches per backend. `solve` covers only `solveBatch`. `withInputAndReadback` also includes opening, appending, status checks and seven field reads per row. Allocation of the host result buffer, closing and result comparisons are outside that interval. |
| Workers | `wasmGC` and `checked` use chunks of 257 rows. The latter runs both backends inside each Worker. The two-Worker one-shot call includes termination. For persistent pools with one or two Workers, the first evaluation includes lazy startup. Two subsequent calls reuse each pool. All six group orders run sequentially. The tool also verifies invalid row 259, cancellation after dispatch, recovery and closure. |
| [Atlas and transect](measure_profiles.mjs) | Record the first one-shot call, opening and the first call after opening separately. Alternate 12 subsequent pairs. Each call reads profile Blobs and collects parsed results. The one-shot arm verifies and parses the atlas again. Opening the section workspace also reads the three profile Blobs once. Compare all 2,657 profile records and all 362 section records, including order. The [three-station reference](../browser/platform/test/transect.mjs) checks both legs and total relative transport at 700 dbar within 10⁻⁸ Sv. |
| [Catalog](measure_catalog.mjs) | Build the grid and block cache once, then reopen the cache. Rotate stream, grid and cache query order for six repetitions, three for inputs over 4 MiB. Compare all returned records and metadata except candidate counts. An untimed probe counts bytes requested through `Blob.slice().arrayBuffer()`, excluding shared slices. These counts describe the reader API. Physical disk activity can differ. |
| Edits | Replace the first row with a newer revision, remove the second and append a new one. Alternate full rebuilds and incremental edits on the same base. Time patch replay separately. Compare the complete ordered payload digest after rebuilding, the exact cache digest after replay, and the original digest after all operations. Repeated identical upserts must preserve the edited file. |

Use the counterexamples when interpreting a speedup. A direction-only count requires every payload byte. An absent float requires zero payload bytes. The nearest synthetic profile is cycle 117 at zero distance, outside the first 100 time-ordered matches. Searches centered at ±180° must return identical ordered results. A stale revision, mismatched patch base, altered patch checksum, corrupt block and truncated cache must each fail.

Every batch checks all seven finite fields against the JS result with `|a − b| ≤ 10⁻¹² × max(1, |a|, |b|)`. Agreement between backends measures implementation consistency. Use the separate GSW-C comparison for scientific validation. Node timings describe these workloads only. Browser rendering, storage throughput, network access and absolute ocean transport lie outside this experiment.

## 怎样解读结果

全部校验成功后才输出一份 JSON。失败时退出码为 1，标准错误仅说明失败阶段。摘要包含输入指纹和计数，分享自有数据的结果前请确认这些信息可公开。程序不输出原始观测、补丁、文件路径、用户名或主机名。`toolSha256` 按上文的五个程序顺序对统一为 LF 的文件分别取摘要，再用 LF 连接十六进制字符串并计算总摘要。构建物直接按字节计算。

计时使用 `performance.now()`，单位为毫秒。偶数个样本的中位数取中间两项的平均值，p10 和 p95 从小到大取第 `ceil(q × n)` 项，首项编号为 1。少于 20 个样本时 p95 即最大值。首次调用单独记录，操作系统文件缓存保持原状。各组数值只代表这次执行。比较前请在相同输入、相同构建和较空闲的设备上重复整条命令。

| 项目 | 计时与核验范围 |
| --- | --- |
| 批量内核 | 默认 2,048 条合成输入。六个独立进程轮换后端加载顺序，分别记录加载和首批耗时。每端预热 64 批，再执行 16 轮，轮流按 JS、Wasm、Wasm、JS 和逆序执行。每块取 16 批平均，每端共测 3,072 批，统计 192 个块均值。`solve` 只含求解，`withInputAndReadback` 另含开批、逐行写入、状态检查及每行七个字段读回。宿主结果数组分配、关批和数值比对在区间外。 |
| Worker | 按 257 行分块，对照默认 Wasm GC 与内部双后端校验模式。临时双 Worker 包含销毁，常驻单、双 Worker 的首次调用包含延迟启动，随后各复用两次。三组的六种次序依次执行。另核对第 259 行错误定位（从零计数）、派发后取消、恢复及关闭。 |
| 图集和断面 | 分开记录第一次普通计算、打开会话与打开后的首次调用，再交替测 12 对。每次都读入剖面并收集解析结果，普通计算每次重新验证和解析图集，断面会话打开时另读三份剖面一次。逐条核对 2,657 条剖面结果和 362 条断面结果。700 dbar 参考压下两段和总相对输运分别与公开参考值核对，容差为 10⁻⁸ Sv。 |
| 目录 | 分别计时网格建立、分块缓存建立及重开。流式、网格、缓存查询轮换次序重复六次，超过 4 MiB 时三次。候选扫描数分别列出，返回记录、顺序和其他元数据必须一致。读字节数用独立探针统计 `Blob.slice().arrayBuffer()` 实际请求量，跳过仅共享的切片，物理磁盘读取量可能不同。 |
| 增删改 | 更新首行、删除次行、追加新行。对同一底本交替执行完整重建和增量更新，另计补丁重放。比较完整有序载荷的摘要、补丁重放后整份缓存的摘要，并确认原件未变。两条相同记录再次写入时，更新后的缓存也须保持不变。 |

反例帮助判断复用适用范围。只按升降方向计数仍需读取全部载荷。不存在的浮标应读取零载荷字节。合成目录中，第 117 周期的距离为零，按时间取前 100 条会漏掉它。以经度 ±180° 为中心的查询必须返回相同顺序。旧修订、底本错误、补丁校验值损坏、数据块损坏和缓存截断均应被拒绝。

每批七个字段逐值检查，要求全部有限，并与 JS 参考值满足 `|a − b| ≤ 10⁻¹² × max(1, |a|, |b|)`。后端一致性和独立科学验证分别报告。这里记录 Node 执行条件下的计算与接口耗时，浏览器绘制、真实磁盘吞吐、网络和海洋绝对输运均超出本实验范围。
