# 沿测线估算河水比例和羽流范围

[返回模块地图](../README.md#模块地图)

## 从一条合成测线开始

```sh
moon run cmd/estuary --target js -- --demo --detail
moon run cmd/estuary --target js -- --line=0:5,5:20,15:30,20:NA,25:34,30:24,35:34 --endmembers=0,35 --threshold=0.2 --max-gap=20 --exchange=200,32,22
moon run cmd/estuary --target js -- --file=transect.csv --endmembers=0.5,34.8 --threshold=0.15 --max-gap=5 --detail
```

前两条命令使用相同的合成测线。河端实用盐度为 0，海端为 35，河水比例达到 20% 对应盐度不高于 28。结果有两段候选羽流，分别为 **0–13 km 和 28–32 km**。20 km 处缺测，15–25 km 不参与计算。全线 35 km 中，可计算区间共 25 km，其中达标长度为 17 km。0 km 即测线起点，向外是否仍有羽流无法判断。

输入可选合成示例、`--line` 传入的逗号分隔“距离:盐度”点对，或表头为 `distance_km,salinity` 的本地 UTF-8 CSV（最多 4 MiB）。沿测线给出 2–65,536 个按距离递增的测点，距离为 0–40,080 km，相邻站至少相隔 1 毫米。盐度在 0–50 内，空字段或 `NA` 表示缺测。应使用同一深度层、同一盐标和相近时段的观测，先剔除质量不合格的值。

## 两端元与边界

[计算接口](../estuary/plume.mbt)中的 `transect(points, river, sea, threshold, max_gap_km, detail=true)` 接受 `Station` 数组，字段为 `km` 和可缺测的 `salinity`。

- `--endmembers` 依次给出河端盐度 Sr 和海端盐度 Sm，默认 0 和 35，要求 Sm − Sr 至少为 0.01。在[两端元保守混合近似](https://bg.copernicus.org/articles/21/2955/2024/)下，河端比例为 (Sm − S)/(Sm − Sr)。若 Sr 大于零，`fresh_fraction` 表示微咸河端水的比例。超出端元区间时保留原始盐度、标记 `outside`，比例留空。
- `--detail` 逐站给出状态和 `gradient_per_km`。梯度为本站减前站的实用盐度差除以距离差，正值表示沿里程增加方向变咸。首站、任一端缺测或域外、间距大于 `--max-gap`（默认 20 km）时留空。此类间断也阻止跨站插值。
- 达到 `--threshold` 的测点标记为 `plume`，其余有效点为 `ambient`。门槛为可分辨的大于 0 且不超过 1 的比例，默认 0.2。间距比较和门槛附近的盐度判断允许双精度舍入误差，纯端元的比例保持 0 或 1。只有相邻有效点跨越门槛时才线性插值得到边界 `crossing`。遇到测线端点、缺测、域外或过大间隔，分别标为 `edge`、`missing`、`outside`、`gap`，区间止于已覆盖的测点。
- `spans` 按里程列出各段。单点也可能达标，若两侧均不支持插值，记录长度为 0。没有可计算的相邻站时 `covered_km` 为 0，`plume_km` 为空。沿线长度不能推算平面覆盖面积。降水、融冰、蒸发或第三种水团也可能改变盐度，筛出的低盐水段不能单独证明河流来源。

## 稳态两层交换流

可追加 `--exchange=Qr,Si,So`，分别输入河流流量（m³/s）、入海口下层流入河口的代表盐度和上层流向外海的代表盐度。河端盐度 Sr 沿用 `--endmembers`。流层盐度需由使用者按输运加权提供，程序不会从表层测线推算。要求 0 < Qr ≤ 10⁷、Sr < So < Si ≤ 50 且 Si − So 至少为 0.01。盐差越小，反算越敏感。

[Knudsen 两层平衡](https://www2.whoi.edu/staff/dralston/wp-content/uploads/sites/147/2022/11/GeyerRalston_Treatise_2011_StronglyStratifiedEstuaries.pdf)假定体积和盐量无净积累、密度近似恒定，忽略其他水源与蒸发。以正的流量大小表示流入 Qi 和流出 Qo，则 Qo = Qi + Qr，Qo × So = Qi × Si + Qr × Sr。`exchange(Qr, Sr, Si, So)` 解出两个流量，并返回体积和盐度通量的闭合残差。后者用无量纲实用盐度作示踪量，不能直接读成盐质量通量。

第二条命令中 Qi 为 440 m³/s，Qo 为 640 m³/s。可参阅[华盛顿大学对河口交换流的说明](https://faculty.washington.edu/pmacc/LO/exchange_flow.html)了解为何两层流量都可能大于河流输入。

## 数学复核

用 36 条合成测线、4,780 个测点进行独立复核。按有理数逐段求出满足盐度条件的区间并取并集，得到 1,198 段（含孤立点）。累计达标长度与程序的最大差小于 5 × 10⁻¹³ km。另用 NumPy 独立求解两条守恒方程，流量最大差小于 2 × 10⁻¹¹ m³/s。[测试](../estuary/plume_wbtest.mbt)覆盖边界等号、微咸河端、双向穿越、域外、缺测、长间隔和退化盐差。上述复核验证计算与边界处理，未用于校准具体河口。
