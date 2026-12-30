# 全球与区域流场，粒子平流和扩散

[返回模块地图](../README.md#模块地图)

在仓库根目录运行。默认流场是无陆地的合成示例，仓库不附带全球洋流数据。第一条命令从赤道附近向东越过日界线，第二条把 8 个粒子置于同一位置并开启扩散。

```sh
moon run cmd/currents
moon run cmd/currents -- --lon=179.99 --lat=0 --steps=6 --dt=600 --particles=8 --diffusion=10 --seed=42
```

输出为 JSON Lines。第一行的 `velocity_m_s` 是起点向东、向北的流速分量，单位 m/s。随后各行按粒子编号给出种子、状态、实际经过秒数和从起点开始的 `lon_lat` 数组。仅查起点可设 `--steps=0`。输入经度 −180° 至 180°，输出用 [−180°, 180°)。`--time` 与流场使用同一秒计时轴。

## 换用自己的网格

下面用一块跨日界线的小网格演示查询。示例的 `--grid` 用单引号包围 JSON，适用于支持这种引号传参的终端。

```sh
moon run cmd/currents -- --grid='{"west":179,"south":-1,"dx":2,"dy":2,"nx":2,"ny":2,"periodic":false,"times_s":[0],"cells":[[0,0],[1,0],[0,1],[1,1]]}' --lon=180 --lat=0 --steps=0
```

中心点的两个分量都是 0.5 m/s。每个 `cells` 元素是一对分量或 `null`。按时间从早到晚，每帧从西南角开始，先往东再往北排列。经纬度以度为单位，`west` 和 `south` 是首个节点的位置，`dx`、`dy` 是正的节点间距，`nx`、`ny` 各至少为 2。区域网格可跨越 180°。全球经度周期网格设 `periodic=true`，要求 `nx × dx = 360°`，不要重复首列。精确极点不定义东西方向。

大网格在 MoonBit 包中导入 `"castiel-io/tethys/currents"`，直接使用 [Field::new](../currents/grid.mbt)。例如以下代码可放入允许抛错的函数。

```moonbit
let cells : Array[@currents.Vector?] = Array::make(
  360 * 161, Some({ east_m_s: 0.2, north_m_s: 0.0 }),
)
let field = @currents.Field::new(-180, -80, 1, 1, 360, 161, [0], cells, periodic=true)
let velocity = field.sample(-179.5, 10, 0)
let track = field.trace({ lon: 179.99, lat: 0 }, 0,
  { dt_s: 600, steps: 24, diffusivity_m2_s: 10, seed: 42 })
```

`Field::new` 接受最多 4,194,304 个时空节点，每个分量的绝对值上限为 20 m/s。`parse_grid` 用于小型 JSON，限 1,048,576 个 UTF-16 码元，命令行长度还受终端限制。时间必须严格递增，一帧视为定常场，多帧只在时间范围内线性插值。空间用双线性插值，格点附近 10⁻⁹ 格内视为重合。任一非零权重节点缺测，查询就返回空值。

使用 [NOAA 目录中的 OSCAR 历史流场](https://data.noaa.gov/metaview/page?header=none&view=getDataView&xml=NOAA%2Fnmfs%2Fswfsc%2Ferd%2Ferddap%2F%2Fiso%2Fxml%2FjplOscar_iso19115.xml)（ERDDAP 编号 `jplOscar`，1/3°、5 日合成）时，可取同一深度的 `u`、`v`。先把纬度改为由南向北，去掉重复的经度覆盖，将无效值转为空值，并从实际 UTC 时间求相对秒数。选择的时间、深度、掩膜和流速代表性由调用者核实。

## 模型与核验边界

[轨迹积分](../currents/particle.mbt)在半径 6,371 km 的球面上对经纬度作[四阶 Runge–Kutta 积分](https://docs.oceanparcels.org/en/latest/user_guide/examples/tutorial_dt_integrators.html)，经度方向的局部长度含纬度余弦。可用 `slip` 加一组恒定的局地漂移分量。每步平流后按[常系数水平扩散](https://docs.oceanparcels.org/en/latest/user_guide/example_diffusion.html)抽取两个独立正态位移，每个方向的方差为 2 K Δt，在局部切面确定方向和距离，再沿大圆移动。相同种子可复算，命令行各粒子的种子按编号递增。

步长 0.001–86,400 秒，步数 0–8,192，K 为 0–10,000 m²/s。每次命令最多 4,096 个粒子，粒子数乘步数最多 262,144。完成返回 `complete`，缺测、超出流场或离开南北纬 89.5° 以内的积分区返回 `no_data`。步长超过最小帧间隔、平流阶段偏移超过半格或扩散距离超过局地较短边的一半时返回 `step_limit`。提前停止保留最后一个完整步，应缩短步长或扩大有效覆盖后重算。检查离散采样点无法保证捕获所有狭窄陆障，缺测也不能判作搁浅。

运行 `moon test currents` 可检查跨缝、时间插值、缺测、定速与变速解析解及扩散统计量。这些数值核验不能代表真实海区的漂移预报精度。

## 两帧 OSCAR 分析流场的数值对照

从上述 OSCAR 产品选取 2011 年 12 月 6 日和 11 日、15 米深度、跨日界线的两个 5 × 5 子网格。对 8 个时空点直接以相邻 8 个节点加权复算，各速度分量最大绝对差小于 9 × 10⁻¹⁵ m/s。跨日界线跟踪 2 小时，步长 600 秒的四阶积分与步长 2 秒的中点法相比，位置差小于 0.8 毫米。此处只比较同一流场中的算法，未对照实测漂流轨迹。
