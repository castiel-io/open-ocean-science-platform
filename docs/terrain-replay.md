# 海床与地形复算 / Terrain replay

[中文](#中文) · [English](#english) · [ETOPO 2022](https://doi.org/10.25921/fd45-gt74) · [ETOPO1 Bedrock](https://gis.ngdc.noaa.gov/arcgis/rest/services/DEM_mosaics/ETOPO1_bedrock/ImageServer) · [Argo GDAC](https://doi.org/10.17882/42182)

## 中文

在源码根目录执行。四段海床和 98 个网格只需 Python 3.10 或更新版本的标准库。默认离线，只有 `--download` 取回缺失输入。`--cache DIR` 可替换默认缓存。不改写既有文件，摘要不符就停止。首条为最小复算，后续项目可选。

```sh
python -B scripts/verify_bed.py --download
python -B scripts/verify_bed.py --download --grids
python -B scripts/test_verify_bed.py
python -B scripts/verify_bed.py --download --workbench
moon build --target js --release --frozen -j 2
python -B scripts/verify_terrain_context.py --download
python -B scripts/verify_terrain_context.py
```

### 从 ETOPO 2022 重建

[站位来源与分辨率](../browser/platform/modules/relief/SOURCES.md)对应三个公开字节清单 [内置](../browser/platform/modules/relief/files.json)、[扩展](../browser/platform/modules/relief/nearby-files.json)及[区域](../browser/platform/modules/relief/region-files.json)。加上[沿程补充](track-bed-extra.csv)，按文件名的起始字节和长度请求 HTTP Range，要求 206、范围、长度及 SHA-256 全部相符。四段只读 17 个范围，共 868,897 字节。加上全部网格共 497 个范围、23,032,039 字节。缓存目录为 `_build/platform/relief/tiles`，重复运行可续取缺项。

程序独立读 15″ surface 版 GeoTIFF，核对 WGS84、EGM2008、像元配准和块索引，解压 256 × 256 的浮点块。按格心双线性插值取负，水深向下为正。四邻任一缺测或非有限即停止，声学四段还要求四邻皆在零面以下。按[公开端点](../browser/platform/data/track-bed.json)在半径 6,371 km 的球上求初始方位角，等分段距不超过 450 m。可用 `--write-track NEW.json` 将复算后的长度和水深写入新文件。

| 起止浮标 | 节点 | 8 倍加密最大差 m | 32 倍加密最大差 m |
|---|---:|---:|---:|
| 6902746 → 6902757 | 472 | 15.307 | 15.307 |
| 6902757 → 6902771 | 495 | 40.509 | 43.890 |
| 6904086 → 6904087 | 168 | 4.686 | 4.905 |
| 5904676 → 5904679 | 400 | 1.561 | 1.633 |

1,535 个节点含一个重复端点，保存到毫米的最大舍入差约 0.000500 m。加密差比较同一模型沿大圆直接取样与发布节点间线性插值。第 2 段加密 32 倍后，在距起点 189.161 km 处直接取样浅 43.890 m。这些离散极值不能界定连续最大差、实测水深精度、声线位置或时延误差。

`--grids` 遍历 49 个局部、49 个区域网格共 1,007,430 个节点。局部 Float32 最大舍入差小于 0.000489 m，区域有符号整米最大差 0.5 m，保留负深度及零值。495 个网格范围中，60 个文件头和 433 个压缩块参与插值，另两个压缩块只覆盖外接矩形的角部，仍核对并解压。5903565/1 的局部网格有 194 处四邻跨日界线。

`--workbench` 用 Node.js 24 调用工作台的海床组装功能。14 组几何输入涵盖正反向、接段、局部和粗网切换、日界线与近岸。单站陆坡沿正东每 125 m 取一点，满 20 km。161 点与直接读取 ETOPO 2022 的最大差约 0.167 m。只选此项时，比四段额外读取一个 31,026 字节的压缩块。测试使用合成的时间与水层范围，仅复核海床组装。

### ETOPO1 与海岸线

`verify_terrain_context.py` 另需 Node.js 24、MoonBit 构建的 terrain 命令和 [GSW-C 编译环境](validation.md)。缓存为 `_build/terrain-context`。重用 [Argo 固定数组读数及 GSW-C 调用](bgc-replay.md)。13 份核心观测含四段的 7 个不同端点，位置取第 1 周期主剖面。9 份观测另核对 14 条剖面和 1,734 个合格层。按[调整值与质控规则](argo.md)筛选三项 QC 均为 1 的层，由 GSW-C 换算正深度。

对每个站位请求 NOAA ETOPO1 基岩版 1′ 的 3 × 3 最近格点邻域和站位本身。核对坐标、分辨率及[高程摘要](etopo1-pins.csv)。按 locationId 将 10 个带符号整米高程以大端 int32 串联后取 SHA-256。半角分按偶数索引取整。2900782/10 在 61.375°E，站位返回水深与西侧一致，为 4,488 m，东侧为 4,450 m。将站位值故意换成东侧值时命令必须拒绝。

7 例最深层浅于全部邻点，1 例无有效层，1 例需复核。6904086/1 最深 1,105.730 m，ETOPO1 中心 1,097 m，邻域 1,059–1,150 m。最浅邻点减最深层为 −46.730 m。ETOPO 2022 局部中心约 1,107.393 m，差值变为 +1.663 m。8 个同位站点的两种中心读数最大相差 196.070 m。版本、空间分辨率和取值方法均不同，任一结果都不足以判断触底。

[1∶1.1 亿海岸线](https://www.naturalearthdata.com/downloads/110m-physical-vectors/110m-coastline/)和[1∶5000 万海岸线](https://www.naturalearthdata.com/downloads/50m-physical-vectors/50m-coastline/)来自 Natural Earth。两个固定压缩包的 VERSION.txt 均标 4.1.0，后者下载页另标 4.0.0。独立解析折线，逐条在有限大圆弧上求最短球面距离。5900400/10 约为 4,402.284 和 986.460 km，说明比例尺能改变最近岸段。结果仅适用于所给线划，不能用于航行。

可按[全球地形说明](../browser/platform/data/README.md#全球地形)取得 4096 × 2048 缩略导出，再加 `--earth-tif browser/platform/data/etopo1.tif`。仅此项要用 Pillow 读取 TIFF。逐像元核对八位纹理，与上述 1′ 查询分开统计。无需下载全球原始格网。

## English

Run the [commands above](#中文) at the source root. Python 3.10+ alone handles tracks and grids. Only `--download` fetches missing inputs. A pin mismatch stops the run. Supply a flat directory with `--cache DIR` to replay offline. The defaults are `_build/platform/relief/tiles` for ETOPO 2022 and `_build/terrain-context` for the separate ETOPO1 and coastline check.

The first command requests 17 checked HTTP byte ranges (868,897 bytes). The three station manifests plus [two extra pins](track-bed-extra.csv) give 497 distinct ranges (23,032,039 bytes) with `--grids`. The reader checks registration, WGS84 and EGM2008, decodes 256 × 256 float tiles, rejects missing neighbors and bilinearly interpolates at 15″ cell centers. Depth is positive downward. All four source neighbors must be wet on these tracks. Using the published endpoints, the program solves the great-circle route on a 6,371 km sphere and subdivides at ≤450 m. Use `--write-track NEW.json` to save recomputed lengths and depths.

The table gives node counts and maximum absolute departures in metres for 8× and 32× sampling. Compare direct model samples with the line joining rounded track nodes. Millimetre storage changes nodes by at most 0.0005 m. The second leg shows how 8× sampling misses a larger departure. These are discrete sensitivity checks. They provide no continuous bound, field accuracy or acoustic timing estimate.

The 98 grids cover 1,007,430 nodes. The test checks Float32 local depths, signed integer regional depths, wrap at ±180°, and two bounding-box blocks unused by interpolation. Node.js 24 adds `--workbench` with 14 geometry cases, including a 20 km eastward slope with 161 samples. The slope uses one extra 31,026-byte range if grids are skipped. Synthetic timing and water-column ranges isolate bed assembly.

The last two commands need Node.js 24, the compiled terrain command, [GSW-C build tools](validation.md) and the [independent Argo reader](bgc-replay.md). Check seven distinct Argo origins plus nine files with 14 profiles and 1,734 eligible levels. For each NOAA ETOPO1 Bedrock request verify nine 1′ neighbors and the station, then hash ten signed big-endian int32 elevations ordered by locationId against [the pins](etopo1-pins.csv). The half-minute tie at 61.375°E agrees with the western node. Substituting the eastern value must fail. Seven profiles clear all nine cells, one has no accepted levels, and one requires review. At 6904086/1 the shallowest ETOPO1 margin is −46.730 m. The ETOPO 2022 local center margin is +1.663 m. Version, scale and sampling all change. Neither establishes contact with the bed.

Both pinned Natural Earth archives identify themselves as 4.1.0. The 1:50 million download page lists 4.0.0. Minimizing distance over finite great-circle arcs at the two scales changes 5900400/10 from 4,402.284 to 986.460 km. Distances refer only to the supplied linework. For an optional pixel check, supply the [reduced 4096 × 2048 export](../browser/platform/data/prepare_earth.py) with `--earth-tif PATH` and Pillow. The display texture is separate from the one-minute samples.
