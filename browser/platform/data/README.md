# 工作台示例数据

[返回工作台](../README.md)

## Argo 浮标

观测数据由国际 Argo 计划和参与该计划的各国项目免费采集和提供。Argo 是全球海洋观测系统的一部分。[Argo GDAC 数据集 DOI 10.17882/42182](https://doi.org/10.17882/42182) · [数据致谢说明](https://argo.ucsd.edu/data/acknowledging-argo/)

[剖面清单](profiles.json)按构建顺序记录相对于 [GDAC 数据目录](https://data-argo.ifremer.fr/dac/) 的路径及原始字节 SHA-256。示例保留未通过质控的文件，便于检查剔除原因。同一文件可能包含多个剖面。30 份文件共复核 3,067 个有效层。其中 31 条剖面各有至少两层可用观测，共 3,066 层，分布在 26 支浮标的 29 个站位。另有一条副剖面仅含一个有效层，参与物性复核，无法绘制连续剖面。黄海、东海和西澳陆架提供较浅的观测。马里亚纳海沟附近的模型中心水深超过 9,000 m，该浮标仅测至约 970 m。各站地形和坐标见[站位表](../modules/relief/SOURCES.md#覆盖范围)。

[轨迹索引](tracks.txt)从 [GDAC 全球核心剖面目录](https://data-argo.ifremer.fr/ar_index_global_prof.txt.gz) 中按上述 27 个浮标编号筛选，保留表头和 2,458 行目录记录，其中包括样例中没有通过质控的浮标。目录提供位置和观测时间，只有清单中列出的周期附带原始剖面。目录快照日期为 2026-12-24。只把时间递增且周期相邻的有效定位连成轨迹。轨迹位移速率不能直接当作海流速度。

### 在线版扩展观测

[20 份扩展观测的原件清单](nearby.json)与内置清单分开。构建时核对原件摘要、目录身份、采样方向、模式、日期、位置及质控，去除人员信息和处理备注，复算后逐行对照。共 6,288 个原始层位，6,270 个有效层、17 个缺测层、1 个质控剔除层。网页核对下载包、处理副本的 SHA-256，并复核逐层物性。原件、公开副本与下载包的摘要分别记为 `sha256`、`public_sha256`、`bundle`。

发布时可从[法国或美国 Argo GDAC](https://argo.ucsd.edu/data/data-from-gdacs/) 读取同一路径的观测文件，两个来源均须匹配固定摘要。全球目录使用构建时获取的快照，两地同步时间可能不同。清单保存快照时间、压缩原件 SHA-256、总数、未定位数以及每个非空 5° × 5° 分区的编号、记录数和 SHA-256。分区从西经 180°、南纬 90° 起按行向东编号，每行 72 格。无位置记录不参与空间查询。检索使用半径 6,371 km 的球面距离，同距优先较新的观测，再按文件路径排序。目录不含观测层、质控结果或实测下界。

盐度换算使用外部提供的 [GSW-C 数表](../../../docs/argo.md#从温盐压观测计算海水性质)。相关方法见 McDougall 与 Barker（2011），[Getting started with TEOS-10 and the Gibbs Seawater (GSW) Oceanographic Toolbox](https://www.teos-10.org/software.htm)。

## 北大西洋一月样本

[区域变化](regional.zh-CN.md)使用 157 条主剖面的[六层抽样值](regional.json)、NOAA [WOA23 一月气候基准](woa-january.json)和[发布包复算记录](regional-check.json)。该专题与可切换的单站演示分开统计。来源、调整值质控、插值限制和复算脚本见[方法说明](regional.zh-CN.md)及[复验步骤](../test/consumers/README.md#复算说明)。

## 沿程声学地形

[四段地形](track-bed.json)取自 [NOAA NCEI ETOPO 2022 v1](https://doi.org/10.25921/fd45-gt74) 的 15 角秒表面高程格网。各段按半径 6,371 km 的大圆弧等分，分段数取站距公里数除以 0.45 后向上取整。端点坐标顺序为经度、纬度。对栅格中心的值双线性插值后取负，深度向下为正，单位米，垂直基准 EGM2008。1,535 个节点包括北大西洋的共享端点，保存到 0.001 m 不代表测深精度。计算中把模型零面近似为海面，未修正潮位和不同基准面的偏移。

北冰洋单站陆坡案例另用 [6904086 站位局部网格](../modules/relief/SOURCES.md)，沿正东每 125 m 取一点，覆盖 20 km。自选测线按端点坐标和站距匹配上述四段，反向时倒序读取。其余区段使用下述全球格网，四邻含非水域高程时按海岸处理。粗地形可能漏掉窄小岛礁和陡坡，局部反射角对此敏感。

## 全球地形

[地球背景纹理](earth.gz)由 NOAA [ETOPO1 基岩模型](https://gis.ngdc.noaa.gov/arcgis/rest/services/DEM_mosaics/ETOPO1_bedrock/ImageServer)双线性降采样后量化。原始模型为 1 角分，含测量、推算及插值数据。冰盖下显示基岩，低于海平面的陆地和冰下盆地也可能呈负值。零米等高线只能粗略表示海岸。近景另见 [ETOPO 2022 站位地形](../modules/relief/SOURCES.md)。

- NOAA National Geophysical Data Center (2009), [ETOPO1 1 Arc-Minute Global Relief Model](https://www.ncei.noaa.gov/metadata/geoportal/rest/metadata/item/gov.noaa.ngdc.mgg.dem%3A316/html), NOAA National Centers for Environmental Information. 访问于 2026-12-24。
- Amante, C. and B. W. Eakins (2009), [ETOPO1 1 Arc-Minute Global Relief Model: Procedures, Data Sources and Analysis](https://doi.org/10.7289/V5C8276M), NOAA Technical Memorandum NESDIS NGDC-24.

常规构建直接读取纹理。如需从 NOAA 重新生成，在本目录执行 `python -B prepare_earth.py` 和 `node pack-earth.mjs`，需要 NumPy、Pillow 和 curl。前者核对 EPSG:4326、像元及高程，得到小端 `uint16` 数组，值为米制高程加 32768。后者校验原始网格后压缩为 4096 × 2048 的八位纹理。行从北向南，列从西向东，像元中心的经纬度分别为 `-180 + (x + 0.5) × 360 / 4096` 和 `90 - (y + 0.5) × 180 / 2048`。

## 溶解氧样本

[oxygen.json](oxygen.json) 选取国际 Argo 计划和各参与国免费提供的四份单周期 S 剖面，来源与致谢见 [Argo GDAC](https://doi.org/10.17882/42182)。各文件链接和复算结果见[实测复算](../../../docs/oxygen.md#实测复算)。`sha256` 对应原始 NetCDF 字节，GDAC 后续修订可能改变摘要。

每行 `samples` 按顺序保存从零开始的层号、压力（dbar）、原位温度（°C）、实用盐度、由固定版本 GSW-C 数表换算的绝对盐度（g/kg）、调整溶解氧及误差（μmol/kg）、温度和盐度调整质量码。仅保留压力及氧调整质量码均为 1 且氧压力偏移为零的配对层。被剔除的测氧层另列在 `rejected`，未测氧层仅计数。四条剖面共 912 个配对层。网页用同一套 MoonBit 函数重新计算深度、密度、氧诊断量和阈值交点。

[oxygen-cycle.json](oxygen-cycle.json) 另存同一 Argo GDAC 来源的 [5905091 第 2 周期](https://data-argo.ifremer.fr/dac/aoml/5905091/profiles/SD5905091_002.nc)，沿用上述字段和质控规则。208 个有效测氧层与第 1 周期配成[跨周期示例](../../../docs/oxygen.md#同一浮标跨周期比较)。仅固定两次观测的输入，共同深度和变化量在运行时计算。

[oxygen-chla.json](oxygen-chla.json) 是 [Argo GDAC 墨西哥湾 4903622 第 30 周期](https://data-argo.ifremer.fr/dac/aoml/4903622/profiles/SD4903622_030.nc)的配对示例。69 个测氧层沿用上述格式。`chlorophyll.samples` 的 43 行依次为原层号、CHLA 调整值和调整误差（mg/m³）。仅保留同层且压力偏移为零的合格观测，未配对原因另列。峰值、积分与温密结构在工作台内计算。参见[筛选与验证](../../../docs/oxygen.md#叶绿素与垂向生态结构)。

## 水下光照样本

[par.json](par.json) 收录 Argo GDAC 的两份单周期 S 剖面节选。[巴芬湾 4901802 第 1 周期](https://data-argo.ifremer.fr/dac/coriolis/4901802/profiles/SD4901802_001.nc)含 214 条光照和 277 条叶绿素观测，[地中海 6901769 第 2 周期](https://data-argo.ifremer.fr/dac/coriolis/6901769/profiles/SD6901769_002.nc)分别为 239 条和 204 条。原件可能更新，`sha256` 对应所用的 NetCDF-4 文件。数据来自国际 [Argo 计划及各国参与项目](https://doi.org/10.17882/42182)，由 Argo 全球数据中心提供。

`par` 和 `chla` 独立保留合格的调整值。`samples` 依次为从零开始的原层号、调整压力（dbar）、调整值、调整误差、压力偏移（dbar）和此前是否断开（1 或 0）。光照单位为 µmol photons m⁻² s⁻¹，叶绿素为 mg/m³。`rejected` 给出剔除层号与原因，`unsampled` 只统计未采样槽位。工作台按[光照筛选规则](../../../docs/optics.md#实测光照与叶绿素)实时计算深度和各项结果。
