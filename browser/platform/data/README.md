# 工作台示例数据

[返回工作台](../README.md)

## Argo 浮标

观测数据由国际 Argo 计划和参与该计划的各国项目免费采集和提供。Argo 是全球海洋观测系统的一部分。[Argo GDAC 数据集 DOI 10.17882/42182](https://doi.org/10.17882/42182) · [数据致谢说明](https://argo.ucsd.edu/data/acknowledging-argo/)

[剖面清单](profiles.json)按构建顺序记录相对于 [GDAC 数据目录](https://data-argo.ifremer.fr/dac/) 的路径及原始字节 SHA-256。示例保留未通过质控的文件，便于检查剔除原因。同一文件可能包含多个剖面。

[轨迹索引](tracks.txt)从 [GDAC 全球核心剖面目录](https://data-argo.ifremer.fr/ar_index_global_prof.txt.gz) 中按上述 7 个浮标编号筛选，保留表头和 928 行目录记录。访问日期为 2026-12-24。只把时间递增且周期相邻的有效定位连成轨迹。轨迹位移速率不能直接当作海流速度。

盐度换算使用外部提供的 [GSW-C 数表](../../../docs/argo.md#从温盐压观测计算海水性质)。相关方法见 McDougall 与 Barker（2011），[Getting started with TEOS-10 and the Gibbs Seawater (GSW) Oceanographic Toolbox](https://www.teos-10.org/software.htm)。

## 全球地形

[地球背景纹理](earth.gz)由 NOAA [ETOPO1 基岩模型](https://gis.ngdc.noaa.gov/arcgis/rest/services/DEM_mosaics/ETOPO1_bedrock/ImageServer)双线性降采样后量化。原始模型为 1 角分，含测量、推算及插值数据。冰盖下显示基岩，低于海平面的陆地和冰下盆地也可能呈负值。零米等高线只能粗略表示海岸。近景另见 [ETOPO 2022 站位地形](../modules/relief/SOURCES.md)。

- NOAA National Geophysical Data Center (2009), [ETOPO1 1 Arc-Minute Global Relief Model](https://www.ncei.noaa.gov/metadata/geoportal/rest/metadata/item/gov.noaa.ngdc.mgg.dem%3A316/html), NOAA National Centers for Environmental Information. 访问于 2026-12-24。
- Amante, C. and B. W. Eakins (2009), [ETOPO1 1 Arc-Minute Global Relief Model: Procedures, Data Sources and Analysis](https://doi.org/10.7289/V5C8276M), NOAA Technical Memorandum NESDIS NGDC-24.

常规构建直接读取纹理。如需从 NOAA 重新生成，在本目录执行 `python -B prepare_earth.py` 和 `node pack-earth.mjs`，需要 NumPy、Pillow 和 curl。前者核对 EPSG:4326、像元及高程，得到小端 `uint16` 数组，值为米制高程加 32768。后者校验原始网格后压缩为 4096 × 2048 的八位纹理。行从北向南，列从西向东，像元中心的经纬度分别为 `-180 + (x + 0.5) × 360 / 4096` 和 `90 - (y + 0.5) × 180 / 2048`。
