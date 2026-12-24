# 溶解氧、饱和度与低氧筛查

[返回模块地图](../README.md#模块地图)

```sh
moon run cmd/oxygen
moon run cmd/oxygen -- --water=35,15,1025 --oxygen=50
moon run cmd/oxygen -- --level=35,35.16504,6,1200 --oxygen=1.8 --unit=mg/L --threshold=2
```

这些示例均为合成数据。第一条命令与第二条等价。实用盐度 35、位温 15 °C、原位密度 1,025 kg/m³ 时，平衡浓度约为 247.78 μmol/kg。输入 50 μmol/kg，得到 1.640 mg/L、20.18% 饱和度和 197.78 μmol/kg 表观耗氧量。

## 输入与计算

使用自定义水样时必须提供氧观测 `--oxygen`。单位默认为 `umol/kg`，也可用 `--unit=mg/L`。两种水样参数互斥。

| 选项 | 按顺序输入 | MoonBit 接口 |
|---|---|---|
| `--water` | 实用盐度 SP、以 0 dbar 为参考的 ITS-90 位温（°C）、原位密度（kg/m³） | [diagnose](../oxygen/oxygen.mbt) |
| `--level` | SP、绝对盐度 SA（g/kg）、ITS-90 原位温度（°C）、海压（dbar） | [at_level](../oxygen/oxygen.mbt) |

`at_level` 用[海水物性模块](../seawater/temperature.mbt)求位温和保守温度，再计算[原位密度](../seawater/state.mbt)。两种盐度须来自同一水样，程序不校验两者在地理位置上的一致性。只有温盐资料时，可直接调用 `solubility(sp, pt0_c)` 求平衡浓度。实际溶解氧须由观测给出。

- `equilibrium_umol_kg` 按 [Garcia 与 Gordon 溶解度拟合及 GSW 说明](https://www.teos-10.org/pubs/gsw/html/gsw_O2sol_SP_pt.html)计算，取含饱和水汽的空气、绝对气压 101,325 Pa 和零海压。深层水样也以位温对应的海面平衡浓度为参照。
- `saturation_pct` 为观测浓度除以平衡浓度再乘 100。`aou_umol_kg` 为平衡浓度减去观测浓度，过饱和时为负值。表观耗氧量受混合和初始饱和度影响，不能单独给出生物耗氧速率。
- `oxygen_mg_l` 将 μmol/kg 乘以 0.0319988 mg/μmol 和原位密度（kg/L）得到。`hypoxic` 仅在浓度严格低于 `--threshold` 时为真。默认采用 [NOAA 常用的 2 mg/L 筛查值](https://coastalscience.noaa.gov/crp/hypoxia/)，不代替特定物种、海区或持续时间的判据。

计算范围为 SP 0–40、位温 −2 至 40 °C、原位密度 950–1,100 kg/m³、氧浓度 0–1,000 μmol/kg，阈值大于 0 且不超过 20 mg/L。使用 `--level` 还须满足海水物性模块的范围。超界或非有限输入返回 `None`，命令以失败状态退出。输入前需自行剔除缺测码、核实单位与质控标记。

## 数值复核

对 169 个盐度与位温组合，用 GSW-C 的 `gsw_o2sol_sp_pt` 逐点核对，平衡浓度最大绝对差小于 3.5 × 10⁻¹³ μmol/kg。再取[南太平洋](argo-5900400.csv)和[北大西洋](argo-6902746.csv)两条浮标剖面共 164 层，独立调用 GSW-C 计算位温、密度及溶解度。配入合成氧观测后，平衡浓度和表观耗氧量的最大绝对差均小于 4.6 × 10⁻¹³ μmol/kg。该复核验证公式与单位转换，不表示浮标实测到了低氧。
