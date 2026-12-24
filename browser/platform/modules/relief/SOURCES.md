# Argo 公开预设周边的海底地形

高程来源为 NOAA National Centers for Environmental Information (2022), [ETOPO 2022 15 Arc-Second Global Relief Model](https://doi.org/10.25921/fd45-gt74)，v1 的 15″ surface 版。[NOAA 产品页](https://www.ncei.noaa.gov/products/etopo-global-relief-model)和[用户手册](https://www.ngdc.noaa.gov/mgg/global/relief/ETOPO2022/docs/1.2%20ETOPO%202022%20User%20Guide.pdf)说明了数据组成、使用许可、WGS84 经纬度和 EGM2008 高程基准。有关地形模型的编制方法见 [MacFerrin et al. (2025)](https://doi.org/10.5194/essd-17-1835-2025)。

这些网格来自综合地形模型，包含测量、估算和插值，不代表每个点都经现场测深。深度为 EGM2008 基准高程的相反数，与实际海平面、旧版 ETOPO1 或 Argo 水层的深度可能存在差异。仅供可视化，不用于航行。构建过程没有添加噪声、平移地形或按观测深度修改海床。

## 覆盖范围

每块中心为对应 Argo GDAC 公开剖面位置。十份示例文件中，2900782 第 10 周期没有通过质量条件的观测层，不配地形。相同浮标同一周期的主副采样共用地形。

| WMO / 周期 | 纬度 ° | 经度 ° | 网格 | 中心水深 m |
|---|---:|---:|---:|---:|
| [5900400 / 1](https://data-argo.ifremer.fr/dac/aoml/5900400/profiles/D5900400_001.nc) | −32.436 | −133.408 | 133 × 97 | 4365.62 |
| [5900400 / 10](https://data-argo.ifremer.fr/dac/aoml/5900400/profiles/D5900400_010.nc) | −32.215 | −133.103 | 133 × 97 | 3955.07 |
| [5900400 / 20](https://data-argo.ifremer.fr/dac/aoml/5900400/profiles/D5900400_020.nc) | −32.805 | −134.371 | 135 × 97 | 4437.49 |
| [5904468 / 1](https://data-argo.ifremer.fr/dac/aoml/5904468/profiles/D5904468_001.nc) | −66.007 | 0.058 | 277 × 97 | 3633.77 |
| [5904676 / 1](https://data-argo.ifremer.fr/dac/aoml/5904676/profiles/D5904676_001.nc) | −48.277 | 79.77 | 169 × 97 | 3413.18 |
| [6902746 / 1](https://data-argo.ifremer.fr/dac/coriolis/6902746/profiles/D6902746_001.nc) | 20.130 | −60.140 | 121 × 97 | 5295.50 |
| [6902746 / 10](https://data-argo.ifremer.fr/dac/coriolis/6902746/profiles/D6902746_010.nc) | 19.242 | −59.534 | 119 × 97 | 5245.87 |
| [6902757 / 1](https://data-argo.ifremer.fr/dac/coriolis/6902757/profiles/D6902757_001.nc) | 21.966 | −59.597 | 123 × 97 | 5784.44 |
| [6904086 / 1](https://data-argo.ifremer.fr/dac/coriolis/6904086/profiles/D6904086_001.nc) | 78.263717 | 9.006555 | 553 × 97 | 1107.39 |

每个网格覆盖东西 52 km、南北 44.8 km，含边界点。半径 6371 km 的球面与局部剖切模型保持一致。东西方向按纬度调整样本数，南北方向间距约 467 m。对每个节点求球面经纬度，再从 ETOPO 像元中心双线性插值。每点以 Float32 存储。运行时 `globalThis.StationRelief['5900400/1']` 等返回 `{lat,lon,w,h,z,source,resolution}`，`z[y*w+x]` 从西北角开始向东、向南递增，水深向下为正，单位为米。

## 重建和核对

- `node build.mjs` 离线读取 `sites.json` 和 `depth.f32`，核对 SHA-256 后生成 `bundle.js`。二进制文件按 `sites.json` 的站点顺序连续存放小端 Float32 水深网格。
- 如需从原始数据重新生成这两个输入文件，可在本目录运行 `python -B prepare.py`，再执行 `node build.mjs`。前一步使用 Python、NumPy、Pillow 和 curl，仅向 NOAA 请求公开 GeoTIFF 文件的指定字节段。7 个头部和 21 个压缩块共约 1.11 MB。预设位置固定写在脚本里，工具不会读取用户导入的文件，不上传坐标或观测。已备好仓库 `_build/platform/relief/tiles/` 缓存后可离线重建。每块来源和 SHA-256 见 `files.json`。文件名中两个整数是字节偏移与长度。
- 备好原始缓存并生成 `bundle.js` 后，`python -B verify.py` 检验缓存散列，用 libtiff 独立解码各数据块，通过 Node 执行 `bundle.js`，再以三维正交基变换重新定位并对 171,011 个深度逐点比较。最大差小于 0.00025 m，衡量的是 Float32 表示及计算差异，不能推断海底数据本身的测量精度。
- 页面嵌入时仅需 `bundle.js`，不再访问在线服务。
