# Argo 公开预设周边的海底地形

高程来源为 NOAA National Centers for Environmental Information (2022), [ETOPO 2022 15 Arc-Second Global Relief Model](https://doi.org/10.25921/fd45-gt74)，v1 的 15″ surface 版。[NOAA 产品页](https://www.ncei.noaa.gov/products/etopo-global-relief-model)和[用户手册](https://www.ngdc.noaa.gov/mgg/global/relief/ETOPO2022/docs/1.2%20ETOPO%202022%20User%20Guide.pdf)说明了数据组成、使用许可、WGS84 经纬度和 EGM2008 高程基准。有关地形模型的编制方法见 [MacFerrin et al. (2025)](https://doi.org/10.5194/essd-17-1835-2025)。

这些网格来自综合地形模型，包含测量、估算和插值，不代表每个点都经现场测深。深度为 EGM2008 基准高程的相反数，与实际海平面、旧版 ETOPO1 或 Argo 水层的深度可能存在差异。仅供可视化，不用于航行。构建过程没有添加噪声、平移地形或按观测深度修改海床。

## 覆盖范围

每块中心对应一个 Argo GDAC 公开观测位置。下表列出内置站位，另有 [20 个按需站位和 49 块区域地形](#按需站位与区域地形)。内置 30 份文件中，2900782 第 10 周期没有通过质量条件的观测层，不配地形。31 条可用剖面对应 29 个站位，同一浮标同一周期的主、副剖面共用网格。海域名称用于定位。表内经纬度为十进制度，北纬、东经为正。模型中心水深和浮标实际观测到的最深一层是两个不同的量。

| 海域 | WMO / 周期 | 纬度 ° | 经度 ° | 网格 | 中心水深 m |
|---|---|---:|---:|---:|---:|
| 南太平洋 | [5900400 / 1](https://data-argo.ifremer.fr/dac/aoml/5900400/profiles/D5900400_001.nc) | -32.436000 | -133.408000 | 133 × 97 | 4365.62 |
| 南太平洋 | [5900400 / 10](https://data-argo.ifremer.fr/dac/aoml/5900400/profiles/D5900400_010.nc) | -32.215000 | -133.103000 | 133 × 97 | 3955.07 |
| 南太平洋 | [5900400 / 20](https://data-argo.ifremer.fr/dac/aoml/5900400/profiles/D5900400_020.nc) | -32.805000 | -134.371000 | 135 × 97 | 4437.49 |
| 南大洋 | [5904468 / 1](https://data-argo.ifremer.fr/dac/aoml/5904468/profiles/D5904468_001.nc) | -66.007000 | 0.058000 | 277 × 97 | 3633.77 |
| 南印度洋 | [5904676 / 1](https://data-argo.ifremer.fr/dac/aoml/5904676/profiles/D5904676_001.nc) | -48.277000 | 79.770000 | 169 × 97 | 3413.18 |
| 北大西洋 | [6902746 / 1](https://data-argo.ifremer.fr/dac/coriolis/6902746/profiles/D6902746_001.nc) | 20.130000 | -60.140000 | 121 × 97 | 5295.50 |
| 北大西洋 | [6902746 / 10](https://data-argo.ifremer.fr/dac/coriolis/6902746/profiles/D6902746_010.nc) | 19.242000 | -59.534000 | 119 × 97 | 5245.87 |
| 北大西洋 | [6902757 / 1](https://data-argo.ifremer.fr/dac/coriolis/6902757/profiles/D6902757_001.nc) | 21.966000 | -59.597000 | 123 × 97 | 5784.44 |
| 北冰洋 | [6904086 / 1](https://data-argo.ifremer.fr/dac/coriolis/6904086/profiles/D6904086_001.nc) | 78.263717 | 9.006555 | 553 × 97 | 1107.39 |
| 黄海 | [2901787 / 1](https://data-argo.ifremer.fr/dac/kma/2901787/profiles/D2901787_001.nc) | 35.539000 | 124.310000 | 69 × 49 | 80.00 |
| 东海 | [1902713 / 10](https://data-argo.ifremer.fr/dac/kma/1902713/profiles/D1902713_010.nc) | 31.165000 | 125.157000 | 67 × 49 | 62.98 |
| 南海 | [2900823 / 17](https://data-argo.ifremer.fr/dac/aoml/2900823/profiles/D2900823_017.nc) | 17.207000 | 116.946000 | 59 × 49 | 4043.18 |
| 西北太平洋 | [5900331 / 1](https://data-argo.ifremer.fr/dac/jma/5900331/profiles/D5900331_001.nc) | 31.955000 | 144.163000 | 67 × 49 | 5779.00 |
| 马里亚纳海沟 | [5900131 / 9](https://data-argo.ifremer.fr/dac/aoml/5900131/profiles/D5900131_009.nc) | 11.304000 | 142.518000 | 59 × 49 | 9316.35 |
| 白令海 | [4901071 / 6](https://data-argo.ifremer.fr/dac/meds/4901071/profiles/D4901071_006.nc) | 55.402000 | -175.964996 | 99 × 49 | 3725.90 |
| 赤道太平洋 | [5902235 / 1](https://data-argo.ifremer.fr/dac/aoml/5902235/profiles/D5902235_001.nc) | -0.031000 | 165.272003 | 57 × 49 | 4383.29 |
| 珊瑚海 | [5900608 / 20](https://data-argo.ifremer.fr/dac/aoml/5900608/profiles/D5900608_020.nc) | -19.276000 | 157.258000 | 61 × 49 | 2470.08 |
| 东南太平洋 | [3900594 / 1](https://data-argo.ifremer.fr/dac/aoml/3900594/profiles/D3900594_001.nc) | -18.020000 | -85.188004 | 61 × 49 | 4535.95 |
| 西澳陆架 | [5901189 / 96](https://data-argo.ifremer.fr/dac/csiro/5901189/profiles/D5901189_096.nc) | -18.788000 | 117.646000 | 61 × 49 | 213.85 |
| 孟加拉湾 | [2900269 / 79](https://data-argo.ifremer.fr/dac/incois/2900269/profiles/D2900269_079.nc) | 12.958000 | 88.072000 | 59 × 49 | 3118.58 |
| 阿拉伯海 | [2900162 / 57](https://data-argo.ifremer.fr/dac/bodc/2900162/profiles/D2900162_057.nc) | 17.541000 | 63.031000 | 59 × 49 | 3726.00 |
| 西南印度洋 | [1900325 / 1](https://data-argo.ifremer.fr/dac/coriolis/1900325/profiles/D1900325_001.nc) | -24.387000 | 59.236000 | 63 × 49 | 4925.70 |
| 地中海 | [6900295 / 28](https://data-argo.ifremer.fr/dac/coriolis/6900295/profiles/D6900295_028.nc) | 37.538000 | 5.027000 | 71 × 49 | 2801.98 |
| 挪威海 | [6900194 / 10](https://data-argo.ifremer.fr/dac/bodc/6900194/profiles/D6900194_010.nc) | 68.071000 | 1.383000 | 151 × 49 | 2748.04 |
| 拉布拉多海 | [4900526 / 1](https://data-argo.ifremer.fr/dac/meds/4900526/profiles/D4900526_001.nc) | 57.801998 | -52.171001 | 107 × 49 | 3556.49 |
| 赤道大西洋 | [1900663 / 1](https://data-argo.ifremer.fr/dac/coriolis/1900663/profiles/D1900663_001.nc) | 0.162000 | -10.359000 | 57 × 49 | 4214.76 |
| 南大西洋 | [1900489 / 161](https://data-argo.ifremer.fr/dac/aoml/1900489/profiles/D1900489_161.nc) | -30.376000 | -25.065000 | 67 × 49 | 4515.18 |
| 德雷克海峡 | [6901971 / 1](https://data-argo.ifremer.fr/dac/coriolis/6901971/profiles/D6901971_001.nc) | -58.156000 | -62.194000 | 107 × 49 | 3907.98 |
| 威德尔海 | [7900091 / 43](https://data-argo.ifremer.fr/dac/coriolis/7900091/profiles/D7900091_043.nc) | -63.738000 | -39.249000 | 127 × 49 | 4648.92 |

每个网格覆盖东西 52 km、南北 44.8 km，含边界点。半径 6371 km 的球面与局部剖切模型保持一致。使用相同的 15″ 源数据，东西方向按纬度调整样本数。97 行网格南北间距约 467 m，49 行网格约 933 m。对每个节点求球面经纬度，再从 ETOPO 像元中心双线性插值。每点以 Float32 存储。运行时 `globalThis.StationRelief['5900400/1']` 等返回 `{lat,lon,region,w,h,z,source,resolution}`，`z[y*w+x]` 从西北角开始向东、向南递增，水深向下为正，单位为米。首次读取某站的 `z` 时，浏览器将对应网格解码为 `Float32Array`，后续访问复用该数组。

## 按需站位与区域地形

[20 份扩展观测](../../data/nearby.json)的局部网格也采用 ETOPO 2022 v1 的 15″ surface 版。网格以剖面文件中的经纬度为中心，保留目录坐标舍入前的精度。每块覆盖 52 × 44.8 km，共 97 行，列数随纬度变化。[站位及尺寸](nearby/sites.json)与 `nearby/depth.f32` 按相同顺序排列，共 300,506 个小端 Float32 水深值。跨日界线时，在连续的经度区间内插值，读取源像元时将东经 180° 以东的列接到西经 180° 一侧。

| 海域 | WMO / 周期 | 局部模型中心水深 m | 观测最深有效层 m |
|---|---|---:|---:|
| 日界线以西 | [5903565 / 1](https://data-argo.ifremer.fr/dac/aoml/5903565/profiles/D5903565_001.nc) | 5235.67 | 1794.16 |
| 日界线以东 | [5904865 / 1](https://data-argo.ifremer.fr/dac/aoml/5904865/profiles/D5904865_001.nc) | 5348.87 | 1997.04 |
| 黄海 | [2901796 / 4](https://data-argo.ifremer.fr/dac/kma/2901796/profiles/D2901796_004.nc) | 80.00 | 38.71 |
| 马里亚纳海沟 | [5905672 / 129](https://data-argo.ifremer.fr/dac/aoml/5905672/profiles/D5905672_129.nc) | 10375.99 | 1982.05 |
| 南非近海 | [1901859 / 29](https://data-argo.ifremer.fr/dac/bodc/1901859/profiles/D1901859_029.nc) | 1746.64 | 1778.93 |

南非近海的最深有效层比模型中心海床深约 32 m。这里保留两者的差异，单凭中心格点不能判定浮标数据有误。

[区域网格](region/sites.json)覆盖上述 49 个站位。每站沿局部东西与南北方向各取 192 km，间隔 2 km，含边界共 97 × 97 点。按与局部网格相同的球面坐标变换从原始地形取样，插值后取整到米，按站位顺序写入 `region/depth.i16`。每块从西北角开始逐行向东、向南存放小端有符号 16 位整数。461,041 个节点中保留了 1,687 个负值和 13 个零值。负值表示高于 EGM2008 基准面，零值也可能来自取整。这些区域网格只覆盖站位周边，远景另用 [ETOPO1 全球网格](../../data/README.md#全球地形)。

## 重建和核对

### 内置站位

- `node build.mjs` 离线读取 `sites.json` 和 `depth.f32`，核对 SHA-256 后生成 `bundle.js`。二进制文件按 `sites.json` 的站点顺序连续存放小端 Float32 水深网格。
- 如需从原始数据重新生成这两个输入文件，可在本目录运行 `python -B prepare.py`，再执行 `node build.mjs`。前一步使用 Python、NumPy、Pillow 和 curl，仅向 NOAA 请求公开 GeoTIFF 文件的指定字节段。28 个头部和 70 个压缩块共约 4.30 MB。预设位置固定写在脚本里，工具不会读取用户导入的文件，不上传坐标或观测。已备好仓库 `_build/platform/relief/tiles/` 缓存后可离线重建。每块来源和 SHA-256 见 `files.json`。文件名中两个整数是字节偏移与长度。
- 备好原始缓存并生成 `bundle.js` 后，`python -B verify.py` 检验缓存散列，用 libtiff 独立解码各数据块，通过 Node 执行 `bundle.js`，再以三维正交基变换重新定位并对 245,883 个深度逐点比较。逐点允许半个本地 Float32 步长和 0.1 µm 的投影计算误差。全网格最大差小于 0.00049 m，衡量的是 Float32 表示及计算差异，不能推断海底数据本身的测量精度。
- 29 个内置站位的局部网格随 `bundle.js` 提供。

### 按需站位和区域网格

在本目录运行 `python -B prepare_nearby.py`，生成 `nearby/` 和 `region/` 下的站位表与深度文件。脚本复用 `prepare.py` 的源文件校验、分块读取和解码方法。[内置清单](files.json)、[按需清单](nearby-files.json)和[区域增量清单](region-files.json)合计去重后包含 60 个 GeoTIFF 文件头和 435 个压缩块，共 22,847,562 字节。缓存目录与内置站位相同。原始字节段齐备后可以断网重建。

运行 `python -B verify_nearby.py`，以 libtiff 解码源像元，独立计算三维坐标并逐点对照。局部网格的最大差小于 0.00049 m，区域网格的最大差不超过 0.5 m。两者分别反映 Float32 存储和整米取整误差，不代表模型与真实海底的偏差。
