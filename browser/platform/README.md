# Tethys 三维海洋工作台

[▶ 在线体验](https://castiel-io.github.io/open-ocean-science-platform/) · [返回工程首页](../../README.md) · [浏览器计算接口](../../docs/browser.md) · [地球几何与地形](../../docs/globe.md)

用支持 WebGL 2 的现代浏览器[打开工作台](https://castiel-io.github.io/open-ocean-science-platform/)，即可查看三维地球、海洋剖面和联动图表。拖入的观测文件只在本机处理。也可[下载发行版单页](https://github.com/castiel-io/open-ocean-science-platform/releases/download/v0.1.0/Tethys.html)，离线使用内置实验。v0.1.0 保留最初的示例及按需数表，不含在线版的附近观测检索。要在完全断网时导入新 Argo 文件、做联合分析或复算断面，请[在本机用原始数表构建](#构建单页)。

## 在线使用

工作台根据浏览器首选语言选择简体中文或英文。顶部「导入数据」旁可选「自动」、中文或 English。切换不会重载页面，当前观测、镜头、参数、回放和打开的面板会保留。浏览器允许本地存储时会记住手动选择，选「自动」可恢复跟随浏览器。语言切换只影响界面，原文件、导出字段和计算值保持不变。

1. 选「地球」，将指针移到球面上或用手指触碰，点击观测光点进入剖面。光点重叠时，在「选择剖面」列表中按浮标编号、周期、日期和深度范围挑选。也可在左侧「观测站位」切换，再点「剖面」。
2. 在「Argo 剖面」里将指针移到剖面曲线或温盐图上，查看对应水层。切到「三维海洋 → 海底地形」，沿东西或南北断面移动指针，海床上的位置标记随之移动。
3. 滚轮缩放，双击复位。点「收起主图」可让出三维视野，点「展开主图」恢复。两侧面板可以分别收起，也可以点「收起两侧面板」看大图。

`Esc` 优先关闭剖面列表或逐层观测表，其次收起窄屏侧栏或主图。桌面端主图和两侧面板都收起时，按 `Esc` 可恢复两侧面板。

### 附近观测

点击或轻触地球上没有光点的地方，也可让画布获得焦点后按回车查询画面中心。坐标以度为单位，西经和南纬为负。可改坐标或半径（0.1–1,000 km），按「查询」。先列可直接打开的剖面，再列全球目录中最近 50 条内其余记录。两组都按距离递增。目录按发布时的快照查询，日期显示为 UTC。分片未取全时会提示计数不完整。原始文件链接指向实时更新的 GDAC，版本可能变化。

试查经度 180、纬度 0、半径 100 km，打开 5903565 第 1 周期。浮标位于东经 179.989°、南纬 0.003°，距查询点约 1.27 km。导出海水物性结果时，`rows` 保留 906 个有效层，`observation` 保存查询、距离、目录身份和文件摘要。浮标档案只在选中后下载。扩展剖面作为独立批次打开。选择原组站位可切回原批次。两组不自动合并成断面。

首次进入地球视角按需获取[扩展清单](data/nearby.json)对应的站位信息。选点查询只下载覆盖该范围的目录分片。站点能从所请求的分片推知大致区域，查询坐标在浏览器中处理。用本版本自行构建的单页只查当前观测组。没有本地地形网格的扩展站位使用示意海床，浅水剖面纵向放大，缺层和观测上下界以外暗显。

浅水剖面若最深观测不足 250 m，且最低声速落在最后一层，工作台在有内部观测层时将声源预设在观测范围约三分之一处。可拖动「声源深度」查看其他层。折射声线到达观测边界或缺测层时停止，图中水平距离来自计算结果。

内置 30 份 Argo 文件，覆盖 29 个可用站位。31 条可选剖面共 3,066 层。另有一条副剖面只有一个有效层，计入整批 3,067 层物性复核。在「数据中心 → 观测质控」导出结果，可逐层核查原始层号和剔除原因。

内置示例打开后即可操作。首次导入 Argo 核心剖面、联合分析或复算断面时，浏览器从 [GSW-C 固定版本](https://github.com/TEOS-10/GSW-C/tree/585a98bc5721cbf17675b4495438c784ba4f8e87) 读取两份数表，核对 SHA-256 后尝试缓存。原始文件地址不可用时，会尝试从 GitHub 文件 API 读取同一提交的内容。两条路径校验同一份 SHA-256，均只请求固定的公共资源地址。连接失败时仍可操作内置剖面，联网后重试即可。

在线示例移除了原文件中的人员信息与处理备注，构建时对照原件检查逐层结果。两者的文件校验值不同。回放快照须使用生成快照时的同一批输入。

## 构建单页

使用 Node.js 24 和 MoonBit 工具链，确保 `node` 与 `moon` 在命令搜索路径中。也可用 `MOON_BIN` 指定 moon 可执行文件的绝对路径。在仓库根目录运行以下命令。

```sh
node browser/platform/build.mjs --download
```

首次运行会从 Argo GDAC 读取 [30 份核心剖面文件](data/profiles.json)，并从 [GSW-C 指定版本](https://github.com/TEOS-10/GSW-C/tree/585a98bc5721cbf17675b4495438c784ba4f8e87) 读取两份原始数表。构建器按 SHA-256 校验内容，将缺少的文件存入 `_build/platform/inputs/`。请遵守 [GSW-C 原版许可](https://github.com/TEOS-10/GSW-C/blob/585a98bc5721cbf17675b4495438c784ba4f8e87/LICENSE)。生成的 `browser/platform/Tethys.html` 含外部输入，供本地使用。

已有输入时，省略 `--download` 即可离线构建。也可将 `TETHYS_INPUT` 指向存放清单中全部 `.nc` 文件的目录，将 `TETHYS_ATLAS` 指向含 `gsw_saar_data.h` 和 `gsw_internal_const.h` 的目录。两个目录均按文件名直接读取。若上游更新了观测文件，校验会中止，保留上次构建的页面。请核对清单，使用与记录匹配的文件。

## 构建在线版

在仓库根目录运行 `node browser/platform/build.mjs --web --download`，再运行 `node browser/platform/test/web.mjs`。用 HTTPS 或本机静态服务器提供 `_build/platform/site/` 下的文件。此版本将地形、主程序和计算线程拆成独立资源，路径相对于站点首页。

要启用全球检索，继续执行下列命令。`index.gz` 是 [GDAC 全球核心剖面目录](https://data-argo.ifremer.fr/ar_index_global_prof.txt.gz) 的本地副本。分片、匹配清单和站点须使用同一次构建。扩展原件默认与内置文件同目录，可通过 `TETHYS_NEARBY_INPUT` 指定单独目录。

```sh
node browser/platform/nearby-index.mjs index.gz _build/platform/site browser/platform/data/nearby.json
node browser/platform/test/nearby-index.mjs index.gz _build/platform/site
node browser/platform/nearby-casts.mjs --download
node browser/platform/test/nearby-casts.mjs
```

启动本机静态服务器后，可用现有 Playwright 环境运行 `python browser/platform/test/nearby.py http://localhost:8000/ --faults`，将地址替换为实际站点。故障检查在测试浏览器内模拟缺片、文件损坏和请求取消。

这一构建同时生成 `_build/platform/release/Tethys.html`。它将在线版示例、计算线程、程序、地形和许可说明合成单页，未内嵌 GSW-C 数表。单独运行 `node browser/platform/release.mjs` 可从同一组站点文件重新生成发行单页。请勿将含原始输入的本机单页作为公开附件。

[自动发布](../../.github/workflows/pages.yml)在 `main` 收到非纯 Markdown 变更时运行，也可以在 [Actions](https://github.com/castiel-io/open-ocean-science-platform/actions/workflows/pages.yml) 对 `main` 手动运行。站点校验通过后，构建并测试当前源码的[零依赖 JavaScript 包](../package/README.md)。站点原有的 `tethys-0.1.0.tgz` 下载地址提供经摘要校验的 [v0.1.0 发行原件](https://github.com/castiel-io/open-ocean-science-platform/releases/tag/v0.1.0)。只发布站点目录。

## 先试三个实验

| 操作 | 可以观察到什么 |
|---|---|
| 选择南太平洋 5900400 第 1 周期，进入「水下声学 → 声道折返与反射」 | 模型按声速剖面计算路径。拖动时间轴查看反射与折返点，再改变发射角或假设海深。 |
| 进入「数据中心 → 浮标目录」，输入 5900400，选择「重建浮标轨迹」 | 地球上的轨迹与周期、日期、位置和平均位移速率同步。内置目录含 27 支浮标的 2,458 条记录，只有样例文件对应的周期附带温盐观测。 |
| 进入「海洋动力 → 地转流断面」，选择实测双站和双站输运 | 比较北大西洋两个站位。默认上下界为 10 和 1,010 dbar，参考压力 1,010 dbar，正值方向为沿测线前进时的左侧。 |

点击「地球」回到远景，默认看海面。切到「海床」能看海岭与海沟，再切回「海面」即可隐藏水下地形。两种底图共用观测光点和镜头位置，双击画面复位。左侧「剖面图层」里的「局部海床」只控制近景剖面。全球变量着色时按图例读数。

当前源码构建的地球沿南北极轴自西向东转动，约 4 分钟一周。拖动时暂停，松手后恢复。指针或手指离开球面时隐藏光点和站位标签。键盘聚焦画布也可查看光点。浏览器请求减少动态效果时，页面默认暂停并保留光点。

普通地球视角和纯海面视角隐藏播放条。声线、逐层观测、浮标轨迹与专题图可用底部进度条按传播时间、深度、周期或图上的坐标回放。拖动进度条会暂停回放，点播放可从当前位置继续。暂停、拖动、重播和倍速都不会改变海浪的节奏。切到后台时暂停绘制，返回后自动恢复。系统开启「减少动态效果」时，海浪保持静止。

## 联合分析

进入「数据中心 → 联合分析」，保留「当前批次」并点「联合复算」。断面按文件顺序排列。右侧按主剖面列出 10–700 m 热含量、指定垂直声程的测距偏差和混合层下最强正 N² 的温度、盐度分量。缺层或超出观测范围时不补值。

以南太平洋 5900400 第 1 周期为例，10–1,000 m 垂直声程按 1,500 m/s 测距，混合层内贡献 −0.92 m，层下贡献 +5.41 m，合计高估 4.49 m。导出完整结果时，`combined.stations` 保留各站的分层结果和质控标记。回放断面快照需要相同的输入文件和目录。

## 数据与解释

七个主题共 36 个视图。顶部「导入数据」提供 30 种输入选项，含不同用途的同类文件。导出内容随当前分析而变。

- **导入观测**　顶部「导入数据 → Argo 核心剖面」接受 CDF-1、CDF-2 和部分 NetCDF-4 文件。工作台先将兼容的 NetCDF-4 核心字段转换为 CDF-1，再按 [Argo 输入范围与质控](../../docs/argo.md#直接读取-argo-文件)处理。
- **查看变量**　选「导入数据 → NetCDF 变量与单位」可读取数值数组，查看缺测和单位换算。符合条件的 NetCDF-4/HDF5 全球规则网格会在地球上着色，切换行号可定位纬线和数据层。[格式限制与热图条件](../../docs/browser.md#工作台文件与全球网格)
- **地球与光照**　云层、日照和海面反光由程序生成，仅用于展示，不代表观测时刻的天气，也不参与计算和导出。近景迎光时，海面碎光随浪起伏，在剖面边缘淡出。海床用深度着色和坡面明暗表现起伏，不叠加反光。海床视图和全球变量图上不绘制云层。
- **地形与水层**　远景使用降采样的 ETOPO1。29 个预设站位配有来自 ETOPO 2022 的 52 × 44.8 km 地形网格。导入的浮标编号、周期或坐标与网格不匹配时显示示意海床。纵向比例随地形调整，海面动画和水层横向纹理用于展示。模型水深可能远超实际观测深度。
- **声线**　内置声速剖面由实测温盐压计算。「声道折返与反射」假设海底水平，「斜坡触底」使用设定斜坡或导入的沿程海床。「多径与传播损失」采用匀速平底模型。这些模型不会自动沿三维地形追踪反射。结果不可用于航行、搜救或预警。
- [地形与浮标数据来源](data/README.md) · [预设站位地形](modules/relief/SOURCES.md) · [气候、潮位与海冰](modules/earthlab/SOURCES.md) · [海水物性与原始数据致谢](../../docs/浮标案例与验证.md#数据致谢)

## 复验

构建完成后，在仓库根目录执行以下检查。浏览器测试可选，需已配置 Python Playwright 和可用的 Chromium 系浏览器。Windows 默认使用 Edge，其他平台默认使用 Chrome，可通过 `TETHYS_BROWSER` 指定 Playwright 浏览器通道。测试截图和临时输出写入 `browser/platform/tmp/`。

```sh
node browser/platform/modules/profiles/verify.mjs
node browser/platform/modules/earthlab/verify.cjs
node browser/platform/modules/oceanlab/verify.mjs
node browser/platform/test/combined.mjs
node browser/platform/test/hdf.mjs
node browser/platform/test/grid.mjs
python -B browser/platform/test/views.py
python -B browser/platform/test/interactive.py
python -B browser/platform/test/globe.py
python -B browser/platform/test/languages.py
```

语言测试遍历专题和导入提示，检查标签、浏览器语言、手动切换、状态保留与窄屏布局。可在 `languages.py` 或 `globe.py` 后附工作台网址复验线上版本。视图测试逐项切换站位、主题与参数，检查无效输入、导出、窄屏面板与减少动态效果设置。交互测试覆盖声线、轨迹、断面重放、物性复核和多类文件导入。海洋专题的测试输入包括公开数据摘数和合成样本。
