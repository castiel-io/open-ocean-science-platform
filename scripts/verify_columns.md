# Stratification, sampling windows and uncertainty · 层结、采样窗口与误差

Why do the steepest temperature change and the strongest stratification occur at different depths? For South Pacific float 5900400, cycle 1, the 50 m window with the largest absolute Conservative Temperature gradient spans 260–310 m. The maximum positive N² spans 125–175 m. At the strongest individual interval below the mixed layer, about 140–170 m, thermal and salinity contributions have opposite signs. Look under `examples` to compare this with North Atlantic float 6902746.

南太平洋浮标 5900400 第 1 周期出现了两个不同的峰值。采用 50 米窗口时，保守温度绝对梯度最大的位置在 260–310 米，最大正 N² 在 125–175 米。混合层以下分层最强的原始层段约在 140–170 米，温度和盐度对 N² 的贡献符号相反。输出的 `examples` 还可对照北大西洋浮标 6902746 的同一周期。

## Run from the repository root · 在仓库根目录复算

Use Python 3.10+, MoonBit 1.0.0-rc3, Node.js 24 and a C compiler. Use `cc` on Linux or macOS, or an x64 developer shell with `cl` on Windows. No additional Python or npm packages are needed. The first command is optional online preparation for the [pinned science inputs](../docs/validation.md). Omit it if the verified cache is already available.

需要 Python 3.10 以上、MoonBit 1.0.0-rc3、Node.js 24 和 C 编译器。Linux 或 macOS 使用 `cc`，Windows 使用可调用 `cl` 的 x64 开发者终端。无需新增 Python 或 npm 包。第一条命令联网准备[固定样本](../docs/validation.md)，已有完整缓存时可省略。

```sh
python scripts/verify_science.py --download
moon build cmd/argo --target js --release --frozen -j 2
moon build cmd/watercheck --target js --release --frozen -j 2
python -B scripts/test_verify_columns.py -v
python -B scripts/verify_columns.py
```

The [boundary tests](test_verify_columns.py) work without cached observations. The final command is offline. Use `--cache DIR` to replace `_build/science`. It reuses [verify_science.py](verify_science.py) to verify all 16 SHA-256 pins, including the nine observations and GSW-C source. It builds the [GSW-C reference bridge](column_reference.c) and a temporary [MoonBit adapter](column_probe.mbt.in) against the checkout’s [seawater package](../seawater/stratification.mbt). Rebuild both commands after a source change. The checker writes one JSON summary on success. A failed check returns status 1 with no partial summary.

[边界测试](test_verify_columns.py)无需观测缓存。最后一条命令离线执行，可用 `--cache DIR` 指向已有缓存。工具复用 [verify_science.py](verify_science.py) 核对 16 个输入的 SHA-256，包括九份观测和 GSW-C 源码。临时目录中编译 [GSW-C 对照程序](column_reference.c)，再从当前[海水库](../seawater/stratification.mbt)源码构建 [MoonBit 驱动](column_probe.mbt.in)。修改源码后重新构建两条命令。校验成功才输出一份 JSON，失败时退出码为 1。

| Check · 核验项 | Expected on the pinned files · 固定输入的预期结果 |
| --- | --- |
| Profiles · 剖面 | 14 total · 10 included · 3 excluded by mode · 1 with no eligible level |
| Selected levels · 合格层 | 1,734 levels · 5,202 adjusted error fields |
| Observed intervals · 实测层段 | 1,724 total · 1,592 positive N² · 132 negative N² |
| Pressure warning · 压力间隔警示 | 1,055 intervals · 113 with negative N² |
| Standard casts · 标准剖面 | 95 intervals across 3 casts |
| 20 m windows · 20 米窗口 | 922 included · 1,028 too coarse |
| 50 m windows · 50 米窗口 | 1,502 included · 388 too coarse |
| All windows · 窗口合计 | 3,840 total · 2,424 included · 1,416 excluded |
| Fixed-pressure cases · 固定海压扰动 | 1,724 × 16 = 27,584 |

## What the checks establish

[Input checks](column_inputs.py) match the same level identity digest as the science comparison. For every selected level, the script independently reads adjusted pressure, temperature, Practical Salinity, their errors and QC flags from fixed-size CDF-1 arrays. This reader is restricted to the nine verified files.

The [driver](verify_columns.py) starts both implementations from measured Practical Salinity, in-situ temperature, pressure and position. Each computes Absolute Salinity and Conservative Temperature. At every interval, the MoonBit result is compared with `gsw_nsquared`. The calculation uses N² = ḡ² (β ΔSA − α ΔCT) / (v ΔP), with midpoint properties and mean endpoint gravity. Downward differences use pressure in pascals, with 10,000 Pa per dbar. The additional `observedSameInputs` comparison feeds identical converted states into both libraries to separate the layer calculation from the conversions.

The 95 reference intervals use `sa`, `ct`, `p` and station latitude from `gsw_check_data.h` and are checked against its `n2` and `p_mid_n2` arrays. For interval slopes the checker propagates the two endpoint tolerances through the finite difference. The checker uses the table’s N² tolerance of about 1.59 × 10⁻¹⁴ s⁻² as a numerical regression bound for the observed and perturbed cases too. Other local bounds include 10⁻⁶ m for mixed-layer depth and 10⁻⁸ in the respective units for window slopes. These limits test numerical agreement. They do not estimate observation accuracy.

[Layer and window controls](column_checks.py) require consecutive original level numbers, strictly increasing pressure and downward depth, and spacing at most 100 m in observations. Standards have their own spacing. The mixed layer uses the first σ₀ increase of 0.03 kg/m³ relative to the interpolated value at 10 m. Peak comparisons check the complete cast and complete intervals below that depth. Temperature, salinity and sound speed retain the sign of the largest absolute gradient. Density and N² use positive maxima. Ties favor the shallower interval. Sound-speed slopes are local Δc/Δz in s⁻¹.

Windows step by 5 m between 10 and 1,000 m. Every contributing original interval must fit the window width. Overlap-weighted slopes and N² are verified against interpolated endpoint differences and a cumulative N² integral. Neighboring windows share data. The two widths cover different eligible depths.

Pressure is held fixed. A warning means Δp ≤ e₁ + e₂, where e₁ and e₂ are the reported pressure errors. This alone cannot establish a reversal. Each endpoint independently takes ± the reported temperature and salinity errors, giving 16 combinations. In the four cases where each variable has the same sign choice at both ends, all 132 originally negative intervals remain negative. With independent endpoints each of the 132 can turn positive, and 1,247 originally positive intervals can turn negative. These are deterministic scenarios without probabilities. Physical overturning and its frequency cannot be inferred from them.

## 复核口径与限制

[输入检查](column_inputs.py)沿用公开科学验证的逐层身份摘要。对每个入选层，另从 CDF-1 原始定长数组直接读取调整后的海压、温度、实用盐度、三项调整误差与质控标志。这个读取器仅覆盖已核验的九份文件。

[复核程序](verify_columns.py)让两套实现分别从实测温盐压及位置换算绝对盐度和保守温度。MoonBit 的层结计算逐段与 `gsw_nsquared` 对照。公式为 N² = ḡ² (β ΔSA − α ΔCT) / (v ΔP)，物性取中点值，重力取两端平均。差值按深层减浅层，压力差从 dbar 乘 10,000 转为 Pa。`observedSameInputs` 另用同一份换算后的温盐值核对公式，可与各自独立换算的结果分开查看。

标准剖面直接读取 `gsw_check_data.h` 的绝对盐度、保守温度、压力和纬度，核对 `n2` 与 `p_mid_n2` 两列。层段梯度的容差由两端数值容差经差商传播得到。程序也将标准表约 1.59 × 10⁻¹⁴ s⁻² 的 N² 容差用于实测与扰动数值回归。另设混合层深度 10⁻⁶ 米、窗口梯度按各自单位 10⁻⁸ 的本地回归阈值。这些阈值衡量计算一致性，不能用于估计观测精度。

[层段与窗口检查](column_checks.py)要求实测层号连续、海压和向下深度严格递增、间距不超过 100 米。标准剖面沿用原有间距。混合层深度按 10 米处的插值 σ₀ 首次增加 0.03 kg/m³ 确定。全剖面和混合层以下完整区间分别核对峰值。温度、盐度、声速按梯度绝对值取峰并保留符号，密度与 N² 只取正峰，并列取浅段。声速梯度为局部 Δc/Δz，单位 s⁻¹。

在 10–1,000 米内每 5 米取窗。只要有重叠的原层段比整个窗口宽就排除该窗。按重叠厚度加权的结果，另用端点插值差和 N² 累积积分核对。相邻窗口共享观测，两种窗宽覆盖的有效深度也不同。

海压保持固定。警示条件是 Δp ≤ e₁ + e₂，e₁、e₂ 为两端压力调整误差。仅凭这一项不能判定层次颠倒。两个端点分别对温度和实用盐度加减各自调整误差，得到 16 种组合。每个变量在两端取同一方向的 4 种组合下，132 个原负值全部保持负号。允许两端独立选择时，这 132 段各有转正的组合，另有 1,247 个原正值可转负。各组合没有概率权重，不能用来推断真实翻转及其发生频率。
