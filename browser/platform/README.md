# Tethys 三维海洋工作台

[▶ 在线体验](https://castiel-io.github.io/open-ocean-science-platform/) · [返回工程首页](../../README.md) · [浏览器计算接口](../../docs/browser.md) · [地球几何与地形](../../docs/globe.md)

用支持 WebGL 2 的现代浏览器[打开工作台](https://castiel-io.github.io/open-ocean-science-platform/)，即可查看三维地球、海洋剖面和联动图表。拖入的观测文件只在本机处理。需要断网使用时，可[构建离线单页](#构建单页)。

## 在线使用

在左侧「观测站位」切换海区，点「剖面」推进到所选位置。内置 11 条可用剖面，分布在 9 个坐标。想看其他站位，可以导入含坐标且通过质控的 Argo 核心剖面。

内置示例打开后即可操作。首次导入 Argo 核心剖面、联合分析或复算断面时，浏览器从 [GSW-C 固定版本](https://github.com/TEOS-10/GSW-C/tree/585a98bc5721cbf17675b4495438c784ba4f8e87) 读取两份数表，核对 SHA-256 后尝试缓存。请求只包含固定的公共资源地址。连接失败时仍可操作内置剖面，联网后重试即可。

在线示例移除了原文件中的人员信息与处理备注，构建时对照原件检查逐层结果。两者的文件校验值不同。回放快照须使用生成快照时的同一批输入。

## 构建单页

使用 Node.js 24 和 MoonBit 工具链，确保 `node` 与 `moon` 在命令搜索路径中。也可用 `MOON_BIN` 指定 moon 可执行文件的绝对路径。在仓库根目录运行以下命令。

```sh
node browser/platform/build.mjs --download
```

首次运行会从 Argo GDAC 读取 [10 份核心剖面](data/profiles.json)，并从 [GSW-C 指定版本](https://github.com/TEOS-10/GSW-C/tree/585a98bc5721cbf17675b4495438c784ba4f8e87) 读取两份原始数表。构建器按 SHA-256 校验内容，将缺少的文件存入 `_build/platform/inputs/`。请遵守 [GSW-C 原版许可](https://github.com/TEOS-10/GSW-C/blob/585a98bc5721cbf17675b4495438c784ba4f8e87/LICENSE)。生成的 `browser/platform/Tethys.html` 含外部输入，供本地使用。

已有输入时，省略 `--download` 即可离线构建。也可将 `TETHYS_INPUT` 指向存放十个 .nc 文件的目录，将 `TETHYS_ATLAS` 指向含 `gsw_saar_data.h` 和 `gsw_internal_const.h` 的目录。两个目录均按文件名直接读取。若上游更新了观测文件，校验会中止，保留上次构建的页面。请核对清单，使用与记录匹配的文件。

## 构建在线版

在仓库根目录运行 `node browser/platform/build.mjs --web --download`，再运行 `node browser/platform/test/web.mjs`。用 HTTPS 或本机静态服务器提供 `_build/platform/site/` 下的文件。此版本将地形、主程序和计算线程拆成独立资源，路径相对于站点首页。

[自动发布](../../.github/workflows/pages.yml)在 `main` 收到非纯 Markdown 变更时运行，也可以在 [Actions](https://github.com/castiel-io/open-ocean-science-platform/actions/workflows/pages.yml) 对 `main` 手动运行。构建、专题测试和站点校验通过后，只发布站点目录。

## 先试三个实验

| 操作 | 可以观察到什么 |
|---|---|
| 选择南太平洋 5900400 第 1 周期，进入「水下声学 → 声道折返与反射」 | 模型按声速剖面计算路径。拖动时间轴查看反射与折返点，再改变发射角或假设海深。 |
| 进入「数据中心 → 浮标目录」，输入 5900400，选择「重建浮标轨迹」 | 地球上的轨迹与周期、日期、位置和平均位移速率同步。内置目录包含 7 支浮标、928 条定位记录，单个周期的目录记录不包含整条温盐剖面。 |
| 进入「海洋动力 → 地转流断面」，选择实测双站和双站输运 | 比较北大西洋两个站位。默认上下界为 10 和 1,010 dbar，参考压力 1,010 dbar，正值方向为沿测线前进时的左侧。 |

用鼠标拖动旋转，滚轮缩放，双击复位。两侧面板可分别收起。底部支持播放、暂停、回放、拖动和变速。悬停在剖面曲线上可定位对应的水层。浏览器请求减少动态效果时，页面默认暂停。

## 数据与解释

- 七个主题共 36 个视图。顶部「导入数据」提供 30 种输入选项，含不同用途的同类文件。导出内容随当前分析而变。重新计算断面快照时仍需原始观测文件和相应的目录。
- 内置剖面经质控得到 11 条可用剖面和 1,844 个有效层。质控拒绝原因保留在导出结果中。详见 [Argo 输入范围与质控](../../docs/argo.md#直接读取-argo-文件)。核心观测使用 CDF-1 或 CDF-2，通用 NetCDF-4/HDF5 只识别容器签名。
- 温盐、密度、声速等派生量由 Tethys 计算。水层横向纹理、海面波动与反光用于展示，水深采用可读的纵向比例。平底、斜坡、合成流场等假设由当前模型给出。地形、声线及近岸结果不可用于航行、搜救或预警。
- [地形与浮标数据来源](data/README.md) · [预设站位地形](modules/relief/SOURCES.md) · [气候、潮位与海冰](modules/earthlab/SOURCES.md) · [海水物性与原始数据致谢](../../docs/浮标案例与验证.md#数据致谢)

## 复验

构建完成后，在仓库根目录执行以下检查。前三项使用 Node.js。后两项为可选浏览器测试，需已配置 Python Playwright 和可用的 Chromium 系浏览器。Windows 默认使用 Edge，其他平台默认使用 Chrome，可通过 `TETHYS_BROWSER` 指定 Playwright 浏览器通道。测试截图和临时输出写入 `browser/platform/tmp/`。

```sh
node browser/platform/modules/profiles/verify.mjs
node browser/platform/modules/earthlab/verify.cjs
node browser/platform/modules/oceanlab/verify.mjs
python -B browser/platform/test/views.py
python -B browser/platform/test/interactive.py
```

视图测试逐项切换站位、主题与参数，检查无效输入、导出、窄屏面板与减少动态效果设置。交互测试覆盖声线、轨迹、断面重放、物性复核和多类文件导入。海洋专题的测试输入包括公开数据摘数和合成样本。
