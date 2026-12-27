# 水下光照与叶绿素异常

[返回模块地图](../README.md#模块地图) · [计算接口](../optics/optics.mbt) · [边界测试](../optics/optics_wbtest.mbt)

```sh
moon run cmd/optics
moon run cmd/optics -- --depth=20 --bottom=80 --factor=3
```

默认生成 4 年合成月序列，首 3 年提供同月基准。第 4 年 5 月提高了叶绿素浓度和光衰减系数，8 月缺少叶绿素观测。逐行 JSON 用 `synthetic` 标明数据来源。把 `--factor` 从 2 改为 3 可观察同一个月的筛查结果如何变化。

## 使用卫星产品

为同一点准备两串从 1 月开始、按时间对齐的逐月数值。通过 `--chl` 和 `--kd` 分别传入逗号分隔的叶绿素 a 浓度（mg/m³）和 490 nm 漫衰减系数（m⁻¹）。`--start` 指定起始年份。使用 `NA` 保留缺失月份，任一观测缺失不影响另一项。最多 2,400 个月，命令行长度还受终端限制。

- [分层光照](../optics/optics.mbt)按各层 Kd 乘以穿过该层的距离，累加成光学厚度 τ。相对水面下方的光照比例为 exp(−τ)。`light` 接受按下界深度递增的多层输入，返回指定深度的透射比例以及光照首次降至 1% 的深度。未在给定水柱中达到时留空。命令行假定每个月从海面到 `--bottom`（默认 100 米）衰减系数均匀，`--depth` 默认 10 米。单波长结果不能直接替代整个光合有效辐射波段的真光层深度。[NASA 海洋光学测量协议](https://oceancolor.gsfc.nasa.gov/files/resources/docs/protocols/Protocols_Ver4_VolVI.pdf)
- [同月筛查](../optics/optics.mbt)对开头 `--baseline` 个完整年份（3–100）逐月取中位数。各月至少有 3 年且覆盖率达到 80% 才能提供基准。随后每月用实测浓度除以正的同月中位数，达到给定倍数时 `elevated` 为真。基期、缺测、基准不足或基准为零时不给判定。倍数大于 1 且不超过 100。**异常只是复查线索**，不能凭叶绿素判定赤潮、藻种或毒性，参见 [NOAA 对藻华的说明](https://oceanservice.noaa.gov/facts/habharm.html)。

输入支持 Kd 0–100 m⁻¹，深度 0–12,000 米，叶绿素浓度为 0 或 10⁻⁹–1,000 mg/m³。产品的质量标记、陆地掩膜和异常值应在输入前处理。

## 实际月序列复核

要查看海面以下的叶绿素分布，可用[叶绿素与垂向生态结构](oxygen.md#叶绿素与垂向生态结构)对照同一浮标的叶绿素、氧、保守温度和位密度异常。下文的卫星月序列用于分析海表随时间的变化。

使用 NASA/GSFC OBPG 的 Aqua MODIS 4 km 月合成[叶绿素](https://coastwatch.pfeg.noaa.gov/erddap/griddap/erdMH1chlamday.html)与 [Kd490](https://coastwatch.pfeg.noaa.gov/erddap/griddap/erdMH1kd490mday.html)，取北纬 36.8125°、西经 122.104164° 的同一格点。2003–2019 年共有 204 个月。以 2003–2012 年为基期，在随后 84 个月中有 18 个月达到同月中位数的两倍。这是单像元异常月数，未进行藻华事件归并或现场确认。

另用高精度十进制逐月计算，倍数和 10 米光照比例最大绝对差均小于 10⁻¹⁴，1% 深度最大绝对差小于 2 × 10⁻¹³ 米。
