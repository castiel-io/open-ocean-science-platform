# A nitrate uncertainty pattern in BGC-Argo pH metadata

[中文说明](#中文说明) · [File hashes and counts](argo-ph.csv) · [MoonBit implementation](../argo/ph_error.mbt) · [Issue #15](https://github.com/castiel-io/open-ocean-science-platform/issues/15)

**The published pH uncertainty field appears to follow a nitrate calculation in six sampled floats.** In 40 B files we found 19,750 pairs of reported pH and oxygen uncertainties. All matched the numerical expression used for nitrate to within 0.000001. Two more files had no reported pH uncertainties. The sample is targeted and comes from a single processing institution, MBARI. It cannot establish a global prevalence.

Treat the affected uncertainties as suspect before weighting observations or propagating errors. The diagnostic preserves the pH observations and QC flags. It cannot establish the accuracy of the sensor or identify the deployed code responsible. We have no confirmation from the data provider.

## Evidence

For [float 1902489, cycle 1](https://data-argo.ifremer.fr/dac/aoml/1902489/profiles/BD1902489_001.nc), the first reported oxygen uncertainty E is 5.20770836 µmol/kg. The three error fields below are unpacked floats. pH is dimensionless. Oxygen and nitrate use µmol/kg. We compare numerical patterns across fields with different units.

| Calculation or field | First level |
|---|---:|
| [Argo pH QC manual v1.1, pp. 20–21, Eq. 10](https://archimer.ifremer.fr/doc/00866/97828/134495.pdf#page=21), √(0.01² + (0.0016 E)²) | 0.013016 |
| MBARI NAVIS pH baseline, [low](https://github.com/SOCCOM-BGCArgo/ARGO_PROCESSING/blob/6c33bb03d5d9ac084a616c0c1d90d3702271dfc2/MFILES/FLOATS/Process_NAVIS_float.m#L2502) or [high](https://github.com/SOCCOM-BGCArgo/ARGO_PROCESSING/blob/6c33bb03d5d9ac084a616c0c1d90d3702271dfc2/MFILES/FLOATS/Process_NAVIS_float.m#L2546) resolution | 0.018332 or 0.028332 |
| [MBARI NAVIS nitrate baseline](https://github.com/SOCCOM-BGCArgo/ARGO_PROCESSING/blob/6c33bb03d5d9ac084a616c0c1d90d3702271dfc2/MFILES/FLOATS/Process_NAVIS_float.m#L2906), 1 + E / 10 | 1.52077084 |
| PH_IN_SITU_TOTAL_ADJUSTED_ERROR in the file | 1.52077079 |

The manual permits operator-specific estimates. Version 1.1 postdates this file's June 2026 processing. The public code distinguishes the two parameters, but the file does not identify a deployed software revision. None of the estimates above should be substituted for the reported value.

- **1902489, cycle 1.** All 510 pH error entries have adjusted pH QC 1. All 509 with oxygen errors match. At all 21 exact pressure overlaps with the separate nitrate group, both error fields agree, including the deepest level where oxygen error is missing.
- **1902489, cycles 1–35.** Of 17,687 pH error entries, 36 lack oxygen errors. All 17,651 remaining pairs match. Of 732 exact pressure overlaps, 726 have identical pH and nitrate errors. At the six differing levels the nitrate error is fixed at 1.5. The evidence supports a shared formula more strongly than a literal column copy.
- **Seven other first cycles.** 1902490–1902493 and [5904655](https://data-argo.ifremer.fr/dac/aoml/5904655/profiles/BD5904655_001.nc) show the pattern. In 5904655 the two fields agree at all 62 co-reported levels. In 1902457 and 5906531 there is insufficient evidence. This is a metadata check across QC categories. For example, 1902490 has adjusted pH QC 3.

These overlaps count reported uncertainties. To check for [nitrate observations at the oxygen minimum](oxygen.md#nitrate-at-the-oxygen-minimum), compare sampling pressures and quality flags for the concentrations themselves.

## Reproduce

Use a Git checkout, MoonBit 1.0.0-rc3 and Node.js 24. Download the linked cycle 1 B file to the repository root, then run the first command. To check the full manifest, use the next two commands with Python 3.10+ and a separate data directory.

```sh
moon run cmd/phcheck --target js --release --frozen -- BD1902489_001.nc
moon build cmd/phcheck --target js --release --frozen
python scripts/verify_ph.py --download samples
```

Only the [replay script](../scripts/verify_ph.py) with `--download` retrieves missing files from Argo GDAC. Omit that flag to use local files only. GDAC may reprocess a filename. A changed SHA-256 prevents comparison against this snapshot. A complete replay reports `42/42 files verified, 19750 pairs, max residual 9.54e-08`. An independent Python CDF reader reproduced the pair counts and maximum residuals. The two readers share the same source observations.

## Reading the result

`@argo.check_ph_error(data)` and the CLI screen one single-cycle B-Argo 3.1 file (classic CDF-1/2, ≤16 MiB, up to 64 groups, 256 parameters and 10,000 levels per group). Mooncakes 0.3.0 includes the library function. Run the CLI from the source checkout. The workbench and npm 0.1.0 do not expose this check. Require one delayed pH group with adjusted or delayed oxygen. Unsupported input fails explicitly.

Use the same group and level for pH and DOXY_ADJUSTED_ERROR. Skip 99999 fills. A match requires an absolute residual below 0.000001. Optional adjusted NITRATE_ADJUSTED_ERROR uses exact raw PRES within the same float, cycle and direction. Duplicate pressures among reported errors are rejected. The nitrate comparison is independent of the alert.

| Status | Interpretation |
|---|---|
| suspect_nitrate_formula | All comparable pairs match, with at least five matches spanning ≥0.001 µmol/kg in oxygen error. |
| partial_match | The same minimum count and spread are met, with some unmatched pairs. Inspect the profile. |
| insufficient | Fewer than five pairs, or at least five matches with too little variation. |
| no_pattern | At least five pairs but fewer than five matches. Other problems may still exist. |

These thresholds are Tethys screening heuristics. They do not change Argo QC. The JSON profile index starts at zero. The manifest records comparable pairs, QC 1 counts across all reported pH errors, missing oxygen errors, exact nitrate overlaps and equal values. JSON omits the maximum residual when no pairs exist.

## 中文说明

在抽查的 8 台浮标、42 份 B 文件中，6 台浮标的 40 份文件出现同一异常。全部 19,750 个可比较层的 pH 调整误差都与硝酸盐误差公式的数值吻合，最大绝对差约为 9.54 × 10⁻⁸。另两份缺少 pH 误差，无法判断。样本集中于同一处理机构，不能推算全球占比。

1902489 首周期的 510 个 pH 误差记录对应的调整质量码均为 1，其中 509 层有同层氧误差，全部吻合。第一个样本记录为 1.52077079，硝酸盐公式得到 1.52077084，手册推荐的 pH 估算约为 0.013016。手册允许另行估算。现有证据高度支持已发布的 pH 误差字段异常，生产环节仍需数据方核实。不能据此判定 pH 测量值错误或传感器损坏，也不能直接用手册估算值覆盖原值。

按[复算步骤](#reproduce)在源码目录运行。首条命令只读本地文件，后两条批量校验[清单](argo-ph.csv)。去掉 `--download` 可离线复算。校验值变化时需区分文件版本。检查器逐层排除填充值，只有同一采样组内至少 5 层吻合、命中层的氧误差跨度至少 0.001 µmol/kg 且全部可比层吻合时，才提示疑似套用硝酸盐公式。部分吻合、证据不足与未检出分别报告。该规则仅用于筛查，原始观测与质量码保持不变。涉及加权或不确定度传播时应先向数据方核实。

这里的重合层数统计的是误差字段。要判断[最低氧处有没有同压硝酸盐](oxygen.md#最低氧处有没有同压硝酸盐)，还需核对浓度读数的采样压力和质量码。

## Data credit

[Argo GDAC, SEANOE](https://doi.org/10.17882/42182). These data were collected and made freely available by the International Argo Program and the national programs that contribute to it. [Argo](https://argo.ucsd.edu/) is part of the Global Ocean Observing System. See [OceanOPS](https://www.ocean-ops.org/) and the [Argo acknowledgement guide](https://argo.ucsd.edu/data/acknowledging-argo/).
