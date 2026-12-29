# Argo 目录、文件与质量控制

[返回模块地图](../README.md#模块地图)

先在全球目录里选站，再用本地观测文件核查质量。命令从仓库根目录运行。浏览器用法见[本地计算](browser.md)。

检查 B 剖面的 pH 调整误差，见[自动筛查与逐文件证据](argo-ph.md#中文说明)。

核对[最低氧处有没有同压硝酸盐](oxygen.md#最低氧处有没有同压硝酸盐)时，需回查 B 文件的原始采样压力。合成剖面上同一行的两个值可能来自不同压力。

## 在全球目录里找观测文件

把 [Argo GDAC 核心剖面索引](https://data-argo.ifremer.fr/ar_index_global_prof.txt.gz) 保存到本地。以下命令用 Node.js 24 流式解压和查询，也可传入解压后的八列 `.txt` 文件。

```sh
moon run cmd/catalog --target js --release -- --wmo=5900400 --box=-135,-34,-132,-31 ar_index_global_prof.txt.gz
moon run cmd/catalog --target js --release -- --start=2026-12-01 --end=2026-12-23 --box=170,-10,-170,10 --limit=200 ar_index_global_prof.txt.gz
moon run cmd/catalog --target js --release -- --near=-179,0,600 --limit=0 ar_index_global_prof.txt.gz
moon run cmd/catalog --target js --release -- --near=180,0,100 --order=distance --limit=10 ar_index_global_prof.txt.gz
```

[查询](../catalog/scan.mbt)取各条件的交集。经纬框依次为西、南、东、北，西界大于东界时跨越 180° 经线。半径按经度、纬度、公里输入。还可用 `--cycle` 选周期、`--direction=A` 选上升或 `--direction=D` 选下沉。`--start`、`--end` 限定观测时间，`--changed-from`、`--changed-to` 限定文件更新时间，均按 UTC、含端点，接受 YYYY-MM-DD 或 YYYYMMDDhhmmss。

首行 `catalog` 给出扫描、命中和实际返回条数。默认的 `--order=time` 按观测时间从早到晚排列，同刻保持原顺序，缺时间的排最后。`--limit` 默认 100，可取 0–100000，0 仅统计。缺位置或坐标越界的条目不参与空间检索。经度超过 180° 且不超过 360° 时会换算并标记 `wrapped`。

要找最近的站位，请同时给出 `--near` 和 `--order=distance`。先检查全部筛选条件，按半径 6,371 km 的球面大圆距离从近到远取前几条。等距时观测较新的优先，缺时间的排在同距离最后，再按文件路径的 ASCII 顺序和原始次序排列。半径含边界，±180° 等价。距离查询的首行还给出 `order` 和 `truncated`，后者表示 `matched` 大于 `returned`。浏览器流式查询、内存网格和分块缓存的参数一致，例如 `{near: "180,0,100", order: "distance", limit: 10}`。

`file` 是相对 GDAC 的 `dac/` 目录的路径，`mode` 取自文件名前缀。目录只定位文件，时间、位置和各层的质量需要用原始剖面核查。查询不会下载观测文件。

重复查询同一目录时，可向 [GridBuilder](../catalog/grid.mbt) 分块传入解压后的内容，调用 `finish()` 建立内存索引。`grid.query(options)` 先筛 5° 网格，再逐条核对；`scanned` 只统计候选记录。`grid.counts()` 由南向北排列 36 行，每行自西向东 72 格，±180° 同归首列。`grid.unlocated` 单列缺位置或坐标越界的记录。索引保留全部记录，单次查询或内存有限时宜用流式扫描。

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

[轨迹](../catalog/track.mbt)一次只看一枚浮标的一个方向，默认上升，下降用 `--direction=D`。浏览器流式扫描、网格和分块缓存都可用 `{track: 1, wmo: "5900400"}` 查询。可叠加时间或空间筛选，编号是否重复以筛选后命中的记录为准。不接受 `limit` 和 `order`，超过十万条时拒绝整条轨迹。

逐点的 `fix` 包含目录条目、地心米坐标和跨 180° 连续的经度。仅连接时间递增、周期编号相邻且唯一的有效点，缺位置、缺时间、重复编号、同刻和周期跳号均断开。最后一行 `track` 汇总有效点、段数和各段球面距离之和。位移除以秒数仅表示两次定位之间的平均位移速率，无法反映水下实际路线或直接测得的海流。位置和时间质量仍须查原始观测。

## 直接读取 Argo 文件

本节处理核心温盐压剖面。带实测溶解氧的单周期 S 文件可用 [BGC-Argo 低氧层分析](oxygen.md#从-bgc-argo-剖面识别低氧层)。含 DOWNWELLING_PAR 的 SD 文件可用[实测光照与叶绿素](optics.md#实测光照与叶绿素)分析真光层。

准备 Node.js 24，将 Argo 浮标 5900400 的[第 1 周期](https://data-argo.ifremer.fr/dac/aoml/5900400/profiles/D5900400_001.nc)和[第 10 周期](https://data-argo.ifremer.fr/dac/aoml/5900400/profiles/D5900400_010.nc)保存到当前目录。

```sh
moon run cmd/argo --target js -- D5900400_001.nc D5900400_010.nc
moon run cmd/argo --target js -- --levels D5900400_001.nc
```

[读取器](../argo/profile.mbt)支持 [Argo 3.1 核心剖面](https://argo.ucsd.edu/data/how-to-use-argo-files/)的 [CDF-1 和 CDF-2（64 位偏移）](https://docs.unidata.ucar.edu/netcdf-c/current/file_format_specifications.html)。`N_PROF` 可以是固定维，也可以是各剖面变量的首维记录轴。记录轴必须给出确定的剖面数并包含完整的交错记录。`N_LEVELS` 和字符串长度均须固定。每批 1–32 个文件，每个至多 16 MiB，合计至多 20 万个观测层位。仅采纳延时模式 D 的调整值，要求位置及温盐压质量码均为 1，时间质量码为 1 或 8（估算）。不支持打包变量、未知记录数的流式文件、CDF-5 或 NetCDF-4/HDF5。

输出为 JSON Lines，每条 `profile` 保留采样方式、质量码、通过层数和各类剔除数。`--levels` 增加通过的 `level` 和逐层剔除的 `rejected`，剖面与层号从 0 开始。整条跳过的剖面只给出状态。重复输入或文件损坏时整批报错。

### 从温盐压观测计算海水性质

将 [GSW-C 指定版本](https://github.com/TEOS-10/GSW-C/tree/585a98bc5721cbf17675b4495438c784ba4f8e87)中的 `gsw_saar_data.h` 和 `gsw_internal_const.h` 原样保存在同一目录。以下命令假设该目录名为 `GSW-C`。程序校验文件内容，只读取数值，不执行其中的代码。

```sh
moon run cmd/argo --target js -- --atlas GSW-C --levels D5900400_001.nc
```

[逐层换算](../observations/convert.mbt)给出深度、绝对盐度、保守温度、密度、声速和 σ₀。剖面摘要给出混合层深度 `mld_m` 和 10–700 m 热含量 `heat_j_m2`。未指定 `--atlas` 时这些量为 `null`，仍可查看质控结果。指定了数表但校验失败或有合格观测层无法换算，整批报错。水柱覆盖不足时，对应诊断量为 `null`。

### 从同一条剖面看声速和层结

```sh
moon run cmd/argo --target js -- --atlas GSW-C --science D5900400_001.nc
moon run cmd/argo --target js -- --atlas GSW-C --path=10,700,3 D5900400_001.nc
```

`--science` 为每条有合格观测层的主、副剖面分别输出一条 [science 记录](../pipeline/science.mbt)。默认算 10–1,000 m 的垂直声程，并从该剖面的最低声速采样点向上和向下各发射一条与水平面成 2° 的声线。`--path` 按顺序指定垂直声程起点、终点（米）及独立的声线角度（0.1–10°）。浏览器可传 `science: true` 或 `science: { topM: 10, bottomM: 700, angleDeg: 3 }`。

- `minimum` 保留原始层号和最低声速。`vertical` 给出单程、往返时间和固定声速换算误差。缺层、层间距超过 100 m 或覆盖不足时，该段声程为 `null`。
- `rays` 区分折返、触及临界速度、缺层和观测边界。两支都折返才给出完整周期，周期距离指水平方向的传播距离。
- [层结分析](../analysis/summary.mbt)分别统计整条剖面（`all`）和混合层以下完整层段（`below_mld`）。记录温盐梯度绝对值峰、最大正位密度梯度和最大正 N²，保留各自层号与符号。N² 及温度和盐度贡献的单位为 s⁻²。海压误差区间重叠和负 N² 单独计数，不据此判定翻转。

### 同一浮标在不同周期变了多少？

```sh
moon run cmd/argo --target js -- --atlas GSW-C --depths=10,500,2000 D5900400_001.nc D5900400_010.nc
```

用 `--compare` 比较 10–2,000 m 间的 13 个默认深度，或用 `--depths` 指定最多 64 个不同深度（米）。[配对](../changes/compare.mbt)仅限同一浮标、同一方向的主剖面，每批最多 64 条主剖面。同一周期出现两个候选主剖面时会报错。每条 `pair` 给出时间质量码、两次采样的球面距离、混合层深度差和热含量差。

`delta` 按后周期减前周期给出五项海水性质的差值。`method_a` 和 `method_b` 标明实测层位（`sample`）、线性插值（`linear`）、中间缺层或间隔超过 100 m（`gap`）、超出覆盖（`outside`）。任一侧缺测，五项差值均为 `null`。

示例中两次观测相距约 37.75 km。10 m 处保守温度升高约 3.79 °C，声速增加约 11.15 m/s，2,000 m 超出观测范围。两次时间均为估算值，差值也包含采样位置变化的影响。

### 探测容器格式，读取带缩放和缺测标记的数值变量

```sh
moon run cmd/cf --target js -- D5900400_001.nc
moon run cmd/cf --target js -- D5900400_001.nc --variable=TEMP_ADJUSTED --units=K
moon run cmd/cf --target js -- D5900400_001.nc --variable=PRES_ADJUSTED --units=Pa
```

第一条命令只检查文件签名，返回 CDF‑1、CDF‑2、CDF‑5、[HDF5](https://support.hdfgroup.org/documentation/hdf5/latest/_f_m_t3.html) 或未知格式。签名不保证文件完整，也不能据此认定 HDF5 文件属于 NetCDF‑4。当前不解码 HDF5、NetCDF‑4 或 CDF‑5 变量。

[`read_variable`](../argo/cf.mbt) 支持 16 MiB 以内的 CDF‑1 和 CDF‑2，包括定长数组和交错记录。所选变量须为一维或二维的有符号字节、短整数、整数、单精度或双精度数，最多 262,144 个元素。`axes` 和 `shape` 保留维度顺序与长度，`values` 按文件顺序展开，最后一维变化最快。

读取时按 [CF 数据打包约定](https://cfconventions.org/cf-conventions/cf-conventions.html#packed-data)先在原始值上检查 `_FillValue`、`missing_value`（最多 16 个）、显式 `valid_range` 或 `valid_min`、`valid_max`，缺测、越界和非有限值保留为 `null`。有效值先乘 `scale_factor` 再加 `add_offset`，两者如同时提供，须为同类型浮点标量。默认保留原单位，支持开尔文与摄氏度、分巴与帕、米与千米之间的显式转换。此接口不执行 Argo 质量控制，筛选合格观测仍用 `cmd/argo`。

复核使用 11 份原始 CDF‑1 文件，每份另生成三种布局，覆盖 CDF‑1、CDF‑2 和交错记录。对 44 份文件逐一核查 5 个变量，共 53,400 个元素，其中 23,296 个缺测。所有有效值和缺测位置均与独立解码结果一致。
