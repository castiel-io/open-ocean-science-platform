# 海上漂移的三个教学实验

[返回模块地图](../README.md#模块地图)

以下参数都是假设值，仅供学习和敏感性比较。**请勿用于海上搜救、溢油处置或其他应急决策。** 即使换入实测流场，结果仍受初始条件、网格缺测和模型简化的限制。

在仓库根目录分别运行以下命令。

```sh
moon run cmd/drift -- --kind=oil
moon run cmd/drift -- --kind=ensemble --params=128,100,0.1
moon run cmd/drift -- --kind=plastic --params=50,1200,1025,0.001,1,4
```

默认在合成流场中从东经 179.99°、赤道处开始，每步 600 秒，共 24 步，水平扩散系数为 2 m²/s，首个种子为 42。可用 `--lon`、`--lat`、`--time`、`--dt`、`--steps`、`--diffusion`、`--seed` 和 `--grid` 调整，单位、网格格式及积分限制见[流场与粒子](currents.md)。每次输出一条 JSON，含情景参数和 `result`。位置均按经度、纬度排列，时间为从释放时刻起算的秒数。

## 表层油团的漂移和质量收支

`--kind=oil --params=1000,5,2,0.03,0.04,0.01` 依次表示初始质量（kg）、风的东向和北向速度（m/s，指向吹去的方向）、风致漂移比例、蒸发与卷入水体的速率（每小时）。油团随给定流速与风速乘漂移比例之和移动。比例取 0–0.1，两项速率各取 0–10。

[油团模型](../drift/oil.mbt)假设两条质量转移途径同时以表层剩余量为基数。两速率之和为 k，经过 t 小时后表层质量为 M₀ exp(−kt)。移出量按两项速率之比分配，k 为零时均不转移。默认四小时后约有 818.73 kg 留在表层、145.02 kg 蒸发、36.25 kg 卷入水体。可把两项速率改为零，核对各步的质量守恒。

真实油品还涉及组成、温度、乳化等因素，见 [NOAA 的风化过程说明](https://gnome.orr.noaa.gov/doc/fate.html)。此处只跟踪一个表层油团及累计转移质量，未模拟油膜面积、岸线、波浪或卷入后输运。缺测时质量收支只计算到最后一个有效位置。

## 初始位置误差与持续速度偏差

`--kind=ensemble --params=32,100,0.1` 依次表示成员数、每个方向的初始位置标准差（m）、每个方向的速度偏差标准差（m/s）。成员数取 2–4096，总步数不超过 262144。位置标准差为 0–100000，速度标准差为 0–2。位置和速度各从两个独立的零均值正态分量抽样。每名成员的速度偏差在整个试验中保持恒定，逐步扩散另用独立的随机数流。

[集合计算](../drift/ensemble.mbt)保留每个成员的起点、偏差、末位置与状态。只用走完整段的成员算地心单位向量均值，再投回球面。按到该中心的大圆距离从小到大排列，以向上取整的 p × n 为名次（从 1 开始），给出 `r50_m`、`r90_m` 和均方根半径 `rms_m`。完成者不足两名或中心方向不确定时 `spread` 留空。`no_data` 和 `step_limit` 计入未完成者，缺失成员可能使范围偏小。

可用 `--diffusion=0` 比较仅有起点误差和仅有速度误差的情景。恒定流速下，后者的位置标准差随时间近似线性增长。这里的半径只描述当前样本的散布，不是经过校准的概率区域。[漂移集合研究](https://arxiv.org/abs/1111.1102)中还涉及目标特性、风场等误差来源。

## 微塑料球的沉降、上浮和输运

`--kind=plastic --params=50,1200,1025,0.001,1,4` 依次表示直径（μm）、颗粒密度和水密度（kg/m³）、动力黏度（Pa·s）、起始深度和水深（m）。将颗粒密度改为 850 可观察上浮，改为 1025 则在原深度漂移。

[球形颗粒模型](../drift/plastic.mbt)按 [Stokes 定律](https://www.ldeo.columbia.edu/~martins/eda/sed_trans.html)计算向下为正的终速 w = (ρₚ − ρ)g d²/(18μ)，直径 d 换成米，g 取 9.80665 m/s²。只接受 1–5000 μm 且 Re = ρ|w|d/μ ≤ 0.1 的情景。水柱各处采用同一水平流场，水深恒定。浮到表面后继续水平移动，向下触底时停止。若预计在两步之间触底，程序将截至触底的全段均分为更短的步长，返回 `actual_dt_s`。短到无法满足 0.001 秒下限时拒绝该情景。实际触底才标记 `deposited=true`。示例中沉速约 0.2384 mm/s，约 12586 秒后到达 4 米深处。

模型忽略非球形阻力、附着生物、湍流垂向混合和再悬浮。不同形状颗粒的实测差异可参见[实验资料](https://www.mdpi.com/2077-1312/12/6/953)。

## 在 MoonBit 中复用

导入 `"castiel-io/tethys/currents"` 和 `"castiel-io/tethys/drift"`。下面代码可放入允许抛错的函数中。三个情景共用 `Release` 和流场，支持替换为调用方准备的网格。

```moonbit
let field = @currents.example()
let source : @drift.Release = {
  start: { lon: 179.99, lat: 0 }, time_s: 0,
  run: { dt_s: 600, steps: 24, diffusivity_m2_s: 2, seed: 42 },
}
let slick = @drift.oil(field, source, {
  mass_kg: 1000, wind: { east_m_s: 5, north_m_s: 2 },
  windage: 0.03, evaporation_h: 0.04, entrainment_h: 0.01,
})
let cloud = @drift.ensemble(field, source, {
  members: 32, start_sd_m: 100, bias_sd_m_s: 0.1,
})
let particle = @drift.plastic(field, source, {
  diameter_um: 50, density: 1200, water_density: 1025, viscosity_pa_s: 0.001,
}, 1, 4)
```

运行 `moon test drift` 可核对解析质量收支、跨日界线统计、缺测、粒径平方关系和触底位置。测试检验实现与模型假设是否一致，未用实际应急事件校准。
