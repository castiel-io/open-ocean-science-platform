# BGC-Argo 原件复验 / BGC-Argo replay

[中文](#中文) · [English](#english) · [原件清单 / Input pins](argo-bgc.csv) · [pH 清单 / pH pins](argo-ph.csv)

## 中文

在源码根目录使用 Python 3.10 或更新版本的标准库、Node.js 24 和 MoonBit。物性计算需要 [GSW-C 的编译环境](validation.md)，仅检查 pH 时可省去 C 编译器。下面第一条命令构建公开的 JS 命令行，第二条在本地运行合成反例，第三条按需读取上游并复验全部六组。

```sh
moon build --target js --release --frozen -j 2
python -B scripts/test_verify_bgc.py
python -B scripts/verify_bgc.py --download
python -B scripts/verify_bgc.py
```

默认离线。首次完整复验约需 33.25 MB，包含 75 份 [Argo GDAC](https://doi.org/10.17882/42182) 文件和 6 份 [GSW-C](https://github.com/TEOS-10/GSW-C/tree/585a98bc5721cbf17675b4495438c784ba4f8e87) 文件。仅 `--download` 会下载缺失项，写入 `_build/science`，也可用 `--cache DIR` 指向自行准备的平铺目录。两个清单中的数据中心、浮标号和文件名对应 `https://data-argo.ifremer.fr/dac/{dac}/{WMO}/profiles/{file}`，pH 文件均来自 aoml。缓存中的原件不改写。文件缺失、摘要变化、数值超差或缺测分类不一致时返回非零退出码。上游同名文件可能重新处理，取得相同 SHA-256 的版本才能复现该批结果。

可用 `--only` 选一组，例如 `python -B scripts/verify_bgc.py --only ph --download`。成功时输出汇总 JSON。下表计数来自固定样本，相同文件可在不同组和不同参数下重复使用。

| 组 / Group | 固定案例与预期 / Cases and expected outcomes |
|---|---|
| `oxygen` | 11 份、1,814 层，2 份无有效氧。间隔 m 与阈值 mg/L 为 (60,2)、(60,1)、(60,6)、(20,2)。最后一组有 189 个单点段，跃层均应留空。 |
| `cycles` | 4 个周期的 6 对，(60,2)、(20,2)、(5,2)、(60,1) 共 7,721 个对齐深度。独立对每期原区间分别作中点积分，按共同厚度求均差。求和顺序可影响约 10⁻¹⁴ mg/L 的末位差。 |
| `chla` | 8 份中 5 份有配对，共 690 层。间隔和阈值为 (60,2)、(5,2)、(60,5)、(60,4.2)。按每个样本代表的厚度复算段内积分。 |
| `par` | 8 份，拟合深度与间隔 m 为 (10,5)、(5,5)、(20,5)、(10,1)。32 组中 15 组可确定 1% 深度，另有断层 8、拟合离散 4、起测过深 4、覆盖不足 1。 |
| `nitrate` | 两支浮标各取 SD、BD 和 D。先取最低合格氧，再以未舍入的原始压力比对。正例有 62 对，其中 14 个硝酸盐调整值为负，保留标记。反例双 QC 1 有 77 行，仅 20 行同压实测，最低氧处无硝酸盐。 |
| `ph` | 42 份 BD 按采样组读数。19,750 对误差符合筛查，另有 40 个缺同层氧误差。按浮标汇总，最大一支占 17,651 对，去除后合计 2,099 对。两份文件证据不足。 |

[氧与同压判定](oxygen.md) · [光照](optics.md) · [pH 异常及数据署名](argo-ph.md#data-credit)。[Argo 的参数模式与采样组](https://argo.ucsd.edu/data/how-to-use-argo-files/)用于定位原始字段。脚本从原件独立读取样本并用 GSW-C 复算物性和[海面氧溶解度](https://www.teos-10.org/pubs/gsw/html/gsw_O2sol_SP_pt.html)。`bgc`、`par`、`cf`、`phcheck` 的输出作为被测结果。硝酸盐配对由校验脚本完成，`cf` 只验证数值字段。检验覆盖本批原件和命令行，未验证工作台全部交互、仪器精度或全球发生率。

## English

Run the commands above from the repository root. They require Python 3.10+ (standard library), Node.js 24, MoonBit and the [compiler setup for GSW-C](validation.md). For pH alone, build `cmd/phcheck` for JS in release mode and add `--only ph`. This group needs no C compiler.

Only `--download` retrieves missing inputs. Download size for all six groups is about 33.25 MB. Files are pinned by SHA-256 and stored by basename in `_build/science` or `--cache DIR`. The manifest URLs follow the GDAC pattern above, with DAC `aoml` for the pH manifest. Existing files are never replaced. A missing or reprocessed file stops replay until the matching revision is available. A successful run prints aggregate JSON. Any failed comparison exits nonzero.

Choose one group with `--only oxygen`, `cycles`, `chla`, `par`, `nitrate` or `ph`. The table lists the fixed parameter pairs in metres and mg/L for oxygen, cycle and chlorophyll checks, and metres for both PAR parameters. Repeated runs share observations. The reference computes cycle means on the original clipped intervals, integrates chlorophyll by sample support widths and fits log PAR. Nitrate sampling is checked at the oxygen minimum using exact raw pressure and independent file joins. The pH check also counts pairs by float. One float accounts for 17,651 of the 19,750 pairs.

[The independent reader](../scripts/bgc_io.py) implements only the [classic NetCDF](https://docs.unidata.ucar.edu/netcdf-c/current/file_format_specifications.html) and [HDF5](https://support.hdfgroup.org/documentation/hdf5/latest/_f_m_t3.html) layouts in these snapshots. It reads the 16 original NetCDF-4 files directly and checks fields projected by the public converter. HDF5 support assumes root hard links and contiguous storage or one complete chunk. The files and measurement conventions are fixed. These checks establish computational consistency within that scope. Sensor accuracy, population prevalence, and the full browser workflow remain outside it. [Argo data credit](argo-ph.md#data-credit)
