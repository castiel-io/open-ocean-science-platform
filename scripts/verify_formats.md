# NetCDF 与 HDF5 复算 / NetCDF and HDF5 replay

从公开源码根目录执行。需要 Python 3.10 以上、Node.js 24 和 MoonBit 1.0.0-rc3。只用 Python 标准库。脚本在 `_build` 下临时生成样例。请保留 [核验入口](verify_formats.py)、[经典文件工具](format_classic.py)、[小型网格构造器](format_grid.py) 和 [工作台读取器调用](format_hdf.mjs)。

From the public source root, use Python 3.10+, Node.js 24 and MoonBit 1.0.0-rc3. No Python packages are required. Keep the four scripts linked above together. Temporary fixtures live under `_build`.

```sh
python -B scripts/verify_formats.py standard
python -B scripts/verify_formats.py standard --download
python -B scripts/verify_formats.py standard --cache _build/format-inputs
python -B scripts/verify_formats.py compat --cache _build/format-inputs
python -B scripts/verify_formats.py all --cache _build/format-inputs
```

| 入口 / Mode | 内容 / Coverage |
|---|---|
| `standard` | 无缓存参数时离线生成经典 CDF 与 HDF5 样本，公开原件标记为跳过。Without cache options, run offline synthetic cases and mark public inputs as skipped. |
| `standard --download` | 首次按摘要获取 11 个 Argo 文件和 2 个 HDF Group 文件，指定 `--cache DIR` 可另选目录。Fetch 13 pinned files into `_build/format-inputs` or the specified cache. |
| `standard --cache DIR` | 复用已有文件，缺失或 SHA-256 不符则失败，不覆盖缓存。Replay offline. Changed or missing files fail without overwriting the cache. |
| `compat` | 单独对照两个读取器的温度单位别名。提供缓存时，检查混合过滤器样本的默认变量选择。Probe four temperature aliases and, with cached data, automatic selection in a mixed-filter file. |
| `all` | 执行标准组和兼容性探针。Run both groups. |

可把 `standard` 换成 `classic`、`argo` 或 `hdf`。`classic` 仅使用合成输入，不加缓存参数。`argo` 需要 `--cache` 或 `--download`。JSON 中 `pass`、`fail` 和 `skipped` 分别表示通过、失败和跳过。已选择的检查失败返回 1，参数错误返回 2。

Select `classic` for generated cases without cache flags, `argo` with `--cache` or `--download`, or `hdf` for workbench tests. JSON distinguishes `pass`, `fail` and `skipped`. A failed check exits 1. Argument errors exit 2.

## 复算范围 / What is counted

- 经典 CDF 用 [Unidata 文件规范](https://docs.unidata.ucar.edu/netcdf-c/current/file_format_specifications.html)构造固定维、交错记录、单一不补齐字节行。按 [CF 打包约定](https://cfconventions.org/cf-conventions/cf-conventions.html#packed-data)核对原始值缺测与范围、负比例、偏移和温压长度单位。The synthetic CDF cases check fixed and interleaved layouts, unpadded rows for one record variable, masks before unpacking, negative scale, offset, and unit conversions.
- 观测来自 [9 份固定原件](verify_science.py)和[公开测线路径](../browser/platform/data/transects.json)中的 `D6904087_001.nc`、`D5904679_001.nc`。Python 大端解码参照只处理这些已核验的原件。核对 `PRES_ADJUSTED` 转 Pa、`TEMP_ADJUSTED` 转 K，以及原单位的 `PSAL_ADJUSTED`、`LATITUDE`、`CYCLE_NUMBER`。脚本按实际输出计数。The independent big-endian reference is specific to the 11 pinned sources. It reads the five named fields, including pressure in Pa and temperature in K.
- 每个原件另建固定 CDF-2、以 `N_PROF` 交错的 CDF-1 与 CDF-2。投影保留非历史字段，省略 `N_HISTORY`，同时比较 `cmd/argo --levels` 的逐条输出。Each original has three projections retaining non-history fields. Fixed CDF-2 and interleaved CDF-1/2 are also compared using `cmd/argo --levels`. **11 个原件，44 个布局，仍是同一批观测。11 sources yield 44 layouts of the same observations.**
- 公开版运行得到 18 条剖面、13,350 个元素，5,824 个缺测。四种布局合计 53,400 次元素比较，23,296 个缺测位置，最大有效值绝对差 0。The public run found 18 profiles, 13,350 elements and 5,824 missing entries. Across all layouts, 53,400 comparisons included 23,296 missing positions. The maximum absolute error was zero.
- [HDF Group 官方数据](https://github.com/HDFGroup/hdf5/tree/hdf5_1.14.6/tools/test/h5dump/testfiles)中的 `tdset.h5` 和 `tfilters.h5` 按[原始样本生成规则](https://github.com/HDFGroup/hdf5/blob/hdf5_1.14.6/tools/test/h5dump/h5dumpgentest.c)逐项核对 2,600 个值，覆盖紧凑、连续、分块、Deflate、Shuffle 和 Fletcher32。外部数据及不支持的过滤器应被拒绝。The two official fixtures check 2,600 values, including compact, contiguous, chunked, Deflate, Shuffle and Fletcher32 layouts. Explicitly unsupported filters and external storage should be rejected.
- 另外按 [HDF5 格式说明](https://support.hdfgroup.org/documentation/hdf5/latest/_f_m_t3.html)生成六组带坐标的四维数据。正向、反向网格可映射，坐标不均匀、重复经线、缺坐标或全部缺测时仍应可读表。Six synthetic four-dimensional files exercise the [grid worker](../browser/platform/src/grid-worker.js). Reversed axes remain mappable. Irregular spacing, duplicate longitudes, missing coordinates and empty fields retain the table only. These checks run under Node without rendering. No native HDF5 interoperability or live NOAA grid is claimed. 未实测图形渲染、原生 HDF5 库互读或 NOAA 实际网格。

## 公开基线的差异 / Public baseline differences

v0.3.0 和 892b441 的 `standard --cache` 组可通过。`compat` 和 `all` 会报告已观察到的失败。经典读取器拒绝 `degrees_Celsius` 与 `degree_Celsius` 互换、`K` 转 `kelvin`、`degC` 转 `K`，HDF5 路径均可转换。`tfilters.h5` 指定九个支持的变量均可读取，留空时遇到不支持的过滤器而失败。

On v0.3.0 and 892b441 the standard checks passed. The compatibility probes and `all` report failures. Classic CDF rejects both directions between the two Celsius spellings, `K` to `kelvin`, and `degC` to `K`. HDF5 handles all four. The mixed-filter file has nine explicitly readable variables but automatic selection fails on an unsupported filter.

0.3.1 的候选构建使用相同的公开输入，`all` 已通过。手动指定不支持的变量仍报错。默认选择优先考虑支持的过滤器组合，解码遇到损坏数据会直接停止。

The 0.3.1 candidate passed `all` on the same pinned inputs. Automatic selection prefers a supported filter pipeline. A damaged payload or an explicitly selected unsupported filter still produces an error.
