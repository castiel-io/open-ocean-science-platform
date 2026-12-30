# From Argo files to sound paths · 从浮标文件到声线

[中文说明](#中文说明) · [Numerical scope](#numerical-scope) · [Data credit / 数据致谢](validation.md#sources-and-credit)

Run these commands from the repository root with Python 3.10+, MoonBit 1.0.0-rc3, Node.js 24 and a C compiler. Use `cc` on Linux or macOS or an x64 developer shell with `cl` on Windows. The optional native build also needs a native MoonBit toolchain. Set up the [project dependencies](../README.md) first. Only commands with `--download` request input files. Omit that flag to verify the pinned cache again.

在源码根目录使用 Python 3.10 以上、MoonBit 1.0.0-rc3、Node.js 24 和 C 编译器。Windows 请用能调用 `cl` 的 x64 开发者终端。请先备好[工程依赖](../README.zh-CN.md)。以下第一组不需要外部观测文件。第二组带 `--download` 的命令联网获取公开输入，重复验证时去掉开关即可。

```sh
moon build cmd/bottom --target js --release --frozen
moon build cmd/multipath --target js --release --frozen
python -B scripts/test_verify_casts.py
python -B scripts/verify_acoustics.py
```

```sh
moon build cmd/argo --target js --release --frozen
python -B scripts/verify_casts.py --download
python -B scripts/verify_acoustics.py --cache _build/science
node browser/platform/build.mjs --web --download
python -B scripts/verify_paths.py --cache _build/science
```

For three backends build two more programs, then use the same geometric reference. 三端对照仅扩展等声速镜像算例。

```sh
moon build cmd/multipath --target wasm-gc --release --frozen
moon build cmd/multipath --target native --release --frozen
python -B scripts/verify_acoustics.py --cache _build/science --all-targets
```

## Numerical scope

[verify_casts.py](../scripts/verify_casts.py) reads public GDAC files with a separate [classic CDF reader](../scripts/bgc_io.py) and evaluates their accepted inputs with [GSW-C](../scripts/january_reference.c). The comparison includes every reported input, uncertainty and accepted or rejected slot for D-mode profiles, other profiles' exclusion status, six computed fields and the presence or absence of each column integral. Only these pinned layouts and data conventions are in scope. The nine-file test is a subset of the 30-file test. There are 53 distinct files across the four groups.

| File list / 来源 | Files / 文件 | Profiles / 剖面 | ≥2 levels / 可用水柱 | Accepted levels / 接受层 | Missing / 缺测 | Failed QC / 质控未过 | MLD / 混合层 | Heat / 热量 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| [Core comparison / 核心对照](../scripts/verify_science.py) | 9 | 14 | 10 | 1,734 | 860 | 49 | 10 | 10 |
| [Built-in / 内置](../browser/platform/data/profiles.json) | 30 | 38 | 31 | 3,067 | 1,046 | 53 | 27 | 23 |
| [Extra stations / 增补](../browser/platform/data/transects.json) | 3 | 6 | 4 | 763 | 522 | 0 | 4 | 2 |
| [Nearby / 附近](../browser/platform/data/nearby.json) | 20 | 20 | 20 | 6,270 | 17 | 1 | 20 | 16 |

Depth is positive down. The mixed layer ends at the first σ₀ increase of 0.03 kg/m³ relative to 10 m. The 10–700 m heat integral uses a linear interpolant of ρ × CT and a heat capacity of 3991.86795711963 J/(kg K). A nonadjacent level or a gap over 100 m stops integration. A valid shallow crossing can coexist with an absent heat integral. Compare `max_abs` to `max_75_term_vs_gibbs`. The latter uses full Gibbs functions for density and sound speed. In the four pinned batches the largest sound-speed difference between formulations was about 0.147 m/s. Agreement between implementations of one approximation cannot establish that accuracy at sea.

[verify_acoustics.py](../scripts/verify_acoustics.py) makes three separate comparisons.

- [Column integrals](../scripts/column_rays.py) use the logarithmic integral of inverse speed. Launches from the sample with minimum speed at 1°, 2°, 3°, 5° and 10° in both directions give 83 turns and 17 observation edges, with 2,841 vertices including starts. The 36 complete cycles require both branches to turn. The 10–1,000 m vertical travel time is a separate calculation.
- Seven launches use the published [South Pacific cast](argo-5900400.csv) and four a synthetic profile. Integrating over ray angle in linear gradients gives 28 refractive turns, 54 surface and 59 bottom reflections. Eight reach the requested range and three stop at the event limit. These [channel examples](acoustics.md) omit phase and absorption.
- [Image paths](../scripts/mirror_check.py) unfold receivers in constant-speed channels, sum physical segment lengths and check ordered arrivals, losses, reflection coordinates and times. Each backend has 32 cases, 293 receiver depths, 2,902 arrivals, 16,350 contacts and six invalid configurations. Of the receiver depths, 98 satisfy the launch and loss criteria, 18 are outside the fan, 23 exceed the loss limit and 154 are unresolved at the specified reflection order.

[verify_paths.py](../scripts/verify_paths.py) exercises the [built workbench Worker](../scripts/path_cases.mjs) and a separate [Cartesian path-length integrator](../scripts/path_reference.py) in a section through a sphere of radius 6,371 km. Use trusted source and freshly built bundles. Without `--cache` the two solvers share the bundled water columns. With the cache, the second solver reconstructs the seven sources from GDAC and GSW-C and verifies station identity, separation, time span, layer gaps and sound speeds. Both use the same bed representation. [Verify the seabed separately](terrain-replay.md).

The eight launches each include a variable case and a reference case. Of 16 paths, 13 reach the requested distance, one stops at a gap and two at the edge of the data. The checks compare 98 intermediate positions and two reflections. They require missing comparisons to remain absent. The workbench uses horizontal steps of 200, 100 and 50 m, reduced to 40, 20 and 10 m on the slope. The independent path-length steps are 25 and 12.5 m or 10 and 5 m respectively. In one JS run with reconstructed water the maximum end-depth difference at the finest settings was 4.4 × 10⁻⁶ m or less. The check allows 2 × 10⁻⁴ m for all three steps. This comparison tests the specified forward trajectories, with no grazing contacts. It gives no bound for real bathymetry, unresolved variability or other launches.

## 中文说明

四批输入共有 53 份不同的公开文件，九文件批次已包含在内置批次中。表中“接受层”包含只剩一层的剖面，这种剖面不能用作连续水柱。程序从原始字段重新筛选，逐层核对输入、误差列和拒绝原因。混合层以 10 米处的 σ₀ 为基准，第一次增加 0.03 kg/m³ 的深度为下界。热量对 10 至 700 米的密度与保守温度乘积做分段线性积分。层号不连续或相邻深度差大于 100 米便截断。有混合层结果的剖面仍可能缺少热量结果。

输出中 `max_abs` 是同一计算方法的不同实现之间的最大差，`max_75_term_vs_gibbs` 是 75 项近似与完整 Gibbs 公式的差。在这些文件中，声速的后一项最大约 0.147 m/s。观测误差、代表性和适用海域还需要单独评估。

- 水柱折返从声速最低层出发。十条水柱、五个角度各向上和向下发射，共 83 条折返、17 条在资料边缘终止。只有上下都折返的 36 组能算完整周期。垂直声程另算。
- 平底声道用一条实测剖面和一条合成剖面，按角度积分重建 11 次发射、141 个事件。三例受事件数上限截断。
- 平行界面上的等声速镜像法逐段累加距离。三个后端各核对 32 场、293 个深度、2,902 条路径与 16,350 个触点。154 个深度达到阶数上限，仍可能存在更高阶路径。
- 沿程传播用球面截面内的直角坐标与实际弧长重新积分。加 `--cache` 时，七个站点用原始观测和 GSW-C 独立重建。五组路线、八次发射各有变速和参考结果，16 条中 13 条到达设定距离，1 条因缺层停止，2 条超出资料范围。共核对途中 98 个位置及两处反射。最细步长下终深最大差约 0.0000043 米，两种计算使用同一海床表达，实际海床离散差异见[地形核验](terrain-replay.md)。
