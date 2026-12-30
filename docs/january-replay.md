# Rebuild the January sample · 重建北大西洋一月样本

[English](#english) · [中文](#中文) · [Selection rows / 筛选凭证](argo-january.csv) · [Driver / 程序](../scripts/verify_regional.py) · [Tests / 反例](../scripts/test_verify_regional.py)

## English

Start in a full source checkout with Python 3.10 or later. The first two commands work offline. They check the ordering and statistics using the **recorded** eligibility decisions, published profiles and NOAA subset. The next two rebuild those decisions from source files. They need a C compiler (`cc` or an x64 Visual Studio developer shell with `cl`). Only `--download` fetches missing files. A mismatch stops the run without replacing existing inputs.

```sh
python -B scripts/test_verify_regional.py
python -B scripts/verify_regional.py
python -B scripts/verify_regional.py --cache _build/january --download
python -B scripts/verify_regional.py --cache _build/january
```

The cache has 227 [Argo GDAC](https://doi.org/10.17882/42182) files, two NOAA distributions and seven [GSW-C files at 585a98b](https://github.com/TEOS-10/GSW-C/tree/585a98bc5721cbf17675b4495438c784ba4f8e87). See [pinned source hashes](../scripts/verify_science.py), [WOA23 hashes](../scripts/january_climate.py) and [sampling method and credits](../browser/platform/data/regional.md). For an existing cache put the files directly in that directory by basename. The compact CSV gives the year, cell, relative GDAC path and absolute time difference in seconds from 16 January 12:00 UTC. Only tried files have a round, SHA-256 and decision. Rank by the rule in the [selection code](../scripts/january_selection.py) before testing eligibility. The six cumulative attempted/retained counts are 160/113, 207/145, 220/154, 223/155, 225/155 and 227/157.

To check the **membership of the candidate pool**, obtain the [global core profile index](https://data-argo.ifremer.fr/ar_index_global_prof.txt.gz) separately. Supply the compressed revision dated 2026-12-24, SHA-256 `583b7f49bb82a7141672314f09de5c7198a0781aa461ecff571d7ec007810897`, for exact replay. For a different revision, the second command reports absent, added and changed keys and keeps the original study sample. It does not certify the historical archive. Both flags can be used with the full cache, one index at a time.

```sh
python -B scripts/verify_regional.py --index ar_index_global_prof.txt.gz
python -B scripts/verify_regional.py --compare-index ar_index_global_prof.txt.gz
```

The [independent extractor](../scripts/january_profiles.py) reads primary adjusted arrays directly from classic NetCDF. A [C program](../scripts/january_reference.c) calls GSW-C, checked at 98 points for nine outputs using each upstream check tolerance. Of 227 trials, 68 lack a usable target and two have position QC 8. The 157 retained profiles have 55,732 eligible source levels. The 942 target slots contain 487 exact, 422 interpolated and 33 missing values. At 100 dbar the contrast of the two periods is +0.783728 °C. Omitting each year once gives +0.667705 to +0.840878 °C. This sensitivity range is descriptive. It cannot establish statistical significance, a full-year trend or a cause.

The WOA23 1991–2020 January ASCII subset agrees at all 12,314 valid cells with the CSV to 0.0005 °C plus 10⁻¹² for rounding, with 94 matching blanks. The script checks 840 annual values per archived interface and outputs 42 period comparisons. Level and annual tolerance is `1e-10 × max(1, |reference|)` in each field's units. Brackets, missing slots and identities must match exactly. This checks sampling and arithmetic. Shared reference data and GSW-C cannot establish instrument accuracy.

## 中文

用含有 `scripts` 和 `browser` 的完整源码，在根目录执行上方命令。Python 3.10 及以上即可做头两项离线检查，使用清单记载的资格判断重排并复算区域统计。加 `--cache` 才会重新读取原始文件、判断资格、核对九项 GSW-C 参考量并重建气候网格。需已有 `cc` 或 Visual Studio x64 开发环境的 `cl`。只有 `--download` 会取回缺项。目录平铺保存 227 份 Argo 文件、两份 NOAA 文件和七份固定版本 GSW-C 文件。同名文件被修订时会停下，不会覆盖旧内容。

[抽样方法和来源](../browser/platform/data/regional.zh-CN.md)说明四格边界、浮标排序、原层质控和单位。凭证只记录年份、格号、GDAC 相对路径和距 1 月 16 日 UTC 正午的秒数绝对值。试过的文件才有轮次、摘要和结论。六轮的累计尝试及入选数见下表。227 份中，68 份无合格目标层，2 份定位质控为 8。留用 157 份，共 55,732 个合格原层。942 个目标位置中原层 487、插值 422、无值 33。

| Round / 轮次 | 1 | 2 | 3 | 4 | 5 | 6 |
|---|---:|---:|---:|---:|---:|---:|
| Tried / 累计尝试 | 160 | 207 | 220 | 223 | 225 | 227 |
| Retained / 累计入选 | 113 | 145 | 154 | 155 | 155 | 157 |

若要查候选是否漏列，另取上方全球目录。`--index` 要求 2026-12-24 的压缩档摘要完全一致。`--compare-index` 接受其他日期，只报告差异和各个选区的覆盖，不改历史样本。历史目录不随仓库分发，重排凭证不能单独证明当时全球目录的完整性。四个选区均按经纬度中点分四格。下表为 2005–2024 年每个格子都有至少两支候选浮标的年份数，未做文件级质控。1 月具备稳定覆盖，另有多个可用月份。不能由此证明事前登记。

### Coverage by month · 每月覆盖

| West, south, width, height (°) / 西界、南界、宽、高 | Jan | Feb | Mar | Apr | May | Jun | Jul | Aug | Sep | Oct | Nov | Dec |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| −65, 20, 10, 5 | 1 | 0 | 3 | 3 | 3 | 2 | 3 | 1 | 1 | 1 | 1 | 0 |
| −65, 20, 10, 10 | 14 | 14 | 14 | 14 | 14 | 15 | 16 | 12 | 11 | 14 | 14 | 14 |
| −65, 20, 15, 10 | 19 | 19 | 19 | 17 | 19 | 19 | 18 | 18 | 18 | 18 | 18 | 19 |
| −70, 20, 20, 10 | 20 | 20 | 20 | 20 | 19 | 20 | 19 | 20 | 19 | 19 | 20 | 20 |

Each entry counts years with two or more candidate floats in **every** quadrant before file-level screening. Other months also meet this coverage criterion. The table provides no evidence of preregistration.

98 个标准点的九个量逐项使用上游容差。WOA23 两种格式的 12,314 个有效值相差不超过 0.0005 °C 加 10⁻¹² 舍入余量，94 个空格相同。逐层物性和各入口 840 个年值用本量单位下的 `1e-10 × max(1, |参考值|)` 核对，原层号、站点和缺测严格相同。共输出 42 组两期对照。100 dbar 的距平差为 +0.783728 °C。每次去掉一年后为 +0.667705 到 +0.840878 °C。该范围只反映这个样本对单一年度的敏感性，不能解释为置信区间或全年变化趋势。复算无法检定仪器准确度。
