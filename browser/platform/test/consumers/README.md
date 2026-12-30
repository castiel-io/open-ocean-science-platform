# Reproduce the January comparison

[Methods and limitations](../../data/regional.md) · [Published run](../../data/regional-check.json) · [中文复算说明](#复算说明)

The workbench, npm and mooncakes use the same [157 casts](../../data/regional.json). This example uses npm 0.1.0 and Mooncakes 0.3.0. The linked workbench snapshot records the original run with both packages at 0.1.0. The packages compute seawater properties. The workbench and [comparison script](check.mjs) supply the [WOA23 field](../../data/woa-january.json) and the same [regional statistics](../../src/regional-stats.js). Agreement checks the published interfaces and numerical consistency. It cannot independently validate the sampling strategy, the observations or the climate field.

## Running the published packages

Use Node.js 24 and MoonBit 1.0.0-rc3+59b6157b9. In a new directory **outside** this repository, copy [npm.mjs](npm.mjs), the [moon](moon) directory and [regional.json](../../data/regional.json). Run the following from that directory with a shell that redirects output as UTF-8. The first MoonBit run needs access to the public registry. If you need to refresh the registry index, run `moon update` from the copied `moon` directory. The native target also needs a supported native toolchain.

```sh
npm install --ignore-scripts --no-save @castiel-io/tethys@0.1.0
node npm.mjs regional.json > npm.json
cd moon
moon run . --target js > ../moon-js.json
moon run . --target wasm-gc > ../moon-wasm-gc.json
moon run . --target native > ../moon-native.json
cd ..
```

Run the checker **in this checkout**. Supply the four output paths in order. For example, with the example directory named `example` next to the repository, run this from the repository root.

```sh
node browser/platform/test/consumers/check.mjs ../example/npm.json ../example/moon-js.json ../example/moon-wasm-gc.json ../example/moon-native.json > comparison.json
```

The checker records the documented versions in `exampleVersions`. Keep the package versions fixed when comparing your outputs. It verifies indices, missing layers, row widths, order and finite output against GSW-C. The absolute tolerance is `1e-10 × max(1, |reference|)`. For each run it substitutes the seven returned values, then recomputes 20 January estimates and both default periods for 6 pressures × 7 variables. Check the maximum absolute errors (`maxAbsolute` per property, `maxSeries` across years, periods and contrasts per variable). Machine precision varies. The browser reuses the archived annual estimates for the chosen windows. The build checks the SHA-256 of the inputs and statistics source after normalizing line endings to LF.

## Interface covered by this example

- **npm 0.1.0** exports `evaluateBatch` and `fields`. The example resolves columns by name and requests the checked JS and Wasm GC backend. Each sample contains Absolute Salinity (g/kg), in situ temperature (°C), sea pressure (dbar) and latitude (degrees north).
- **mooncakes 0.3.0** exposes `seawater.conservative_temperature`, `seawater.state` and `seawater.depth_m`. State takes Conservative Temperature. Passing in situ temperature directly to state would change the result.
- Each consumer writes a JSON array with one row per valid layer, in source order. Each row contains zero-based profile and pressure indices followed by CT, in situ density, sound speed, sigma-zero, depth, thermal expansion and saline contraction. The example uses the supplied Absolute Salinity and in situ temperature. Neither package performs Argo quality control or the regional analysis in this example. Internal worker messages and the sample file layout are specific to this checkout.

## 复算说明

[方法与适用范围](../../data/regional.zh-CN.md) · [四组发布包结果](../../data/regional-check.json)

在仓库外的独立目录放入 `npm.mjs`、`moon` 子目录和 `regional.json`，按上方命令用 Node.js 24 和 MoonBit 1.0.0-rc3+59b6157b9 输出四份 UTF-8 JSON。回到仓库根目录执行校验脚本，依次传入 npm、MoonBit JS、Wasm GC 和原生运行结果。原生目标需要对应工具链。首次获取依赖需要联网。本例使用 npm 0.1.0 与 Mooncakes 0.3.0。上方链接中的工作台历史记录保留两个包均为 0.1.0 时的结果。两个包只负责物性复算，工作台另行匹配气候基准并统计区域均值。

npm 使用 `evaluateBatch` 和 `fields`，依列名取值。每层输入为绝对盐度、原位温度、海水压力与纬度。MoonBit 先用 `conservative_temperature` 转为保守温度，再传给 `state`，另用 `depth_m` 计算深度。每行保留从零起算的剖面与压力索引，随后依次是保守温度、原位密度、声速、位密度异常、深度、热膨胀系数和盐收缩系数。

`exampleVersions` 记录示例要求的版本，输出文件本身不含工具链信息。校验器检查顺序、缺测位置与有限数值，逐项允许的绝对误差为 `1e-10 × max(1, |参考值|)`。再把各端的物性代回同一套区域算法，核对 42 组序列、默认两期均值和差值。页面按当前所选年份汇总已发布包的离线复算结果。包的共同实现、输入的绝对盐度与原位温度、工作台聚合代码不构成彼此独立的科学验证。此次复验范围限于上列公开接口与版本，工作线程消息和样本结构不属于包的接口承诺。
