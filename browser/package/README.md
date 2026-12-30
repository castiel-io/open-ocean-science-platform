# @castiel-io/tethys

Run Tethys in Node.js or a browser. The archive includes the JavaScript engine, module workers and Wasm GC seawater kernel. There are no runtime dependencies or installation scripts.

## Node.js 24+ and TypeScript

Install [0.1.0 from the npm registry](https://registry.npmjs.org/@castiel-io/tethys/0.1.0).

```sh
npm i @castiel-io/tethys@0.1.0
```

Alternatively, install the versioned archive directly, or download it for offline installation.

```sh
npm install https://github.com/castiel-io/open-ocean-science-platform/releases/download/v0.1.0/tethys-0.1.0.tgz
```

For a local copy use `npm install ./tethys-0.1.0.tgz`. Import the package by name in an ES module. TypeScript declarations cover the main entry and the `/bulk` and `/argo` subpaths. They ship with the archive. No additional runtime dependency is required.

Save these four lines as `sample.mjs` and run `node sample.mjs`.

```js
import { evaluateBatch, fields } from '@castiel-io/tethys'
const sample = Float64Array.of(35, 10, 1000, 30)
const values = await evaluateBatch(sample, { backend: 'js' })
console.log(Object.fromEntries(fields.map((k, i) => [k, values[i]])))
```

This sample gives a density of **1031.31 kg/m³** and a sound speed of **1505.94 m/s**. Each row of the input contains **Absolute Salinity** (g/kg), in-situ temperature (ITS-90 °C), sea pressure (dbar) and latitude (degrees). Apply quality control and convert Practical Salinity to Absolute Salinity before calling this function.

`evaluateBatch` accepts 1–262,144 rows in a non-shared `Float64Array`. It returns a new `Float64Array` in the same row order. Each row contains seven consecutive values.

| Field | Quantity | Unit |
| --- | --- | --- |
| `ct_c` | Conservative Temperature | °C |
| `rho_kg_m3` | In-situ density | kg/m³ |
| `sigma0_kg_m3` | Potential density anomaly at 0 dbar | kg/m³ |
| `speed_m_s` | Sound speed | m/s |
| `alpha` | Thermal expansion coefficient | 1/K |
| `beta` | Saline contraction coefficient | kg/g |
| `depth_m` | Depth below the surface | m |

Choose `js` for JavaScript, `wasm-gc` (default) for WebAssembly GC, or `checked` to compare both backends for each value. The last two require Wasm GC. A discrepancy above `1e-12 * max(1, abs(a), abs(b))` rejects the checked batch. This comparison tests backend agreement. Scientific accuracy also depends on the input and the equations' validity ranges.

For repeated calls, use `createBatchPool({ backend: 'js' })`, await `pool.evaluate(samples)` and call `await pool.close()` in a `finally` block. Import from `@castiel-io/tethys/bulk` to load only the batch API.

## Check an Argo profile

Pass a local Argo NetCDF classic (CDF-1 or CDF-2) profile to the JavaScript engine. In Node.js, run this example as `node profile.mjs path/to/profile.nc`.

```js
import { readFile } from 'node:fs/promises'
import { analyze } from '@castiel-io/tethys'
const rows = await analyze({ files: [await readFile(process.argv[2])] })
console.log(rows)
```

In a browser, use a `File` from a file input. The default call returns quality-control summaries. Physical quantities that require the salinity atlas remain unavailable until you supply the verified GSW-C tables. The package includes no observation files or atlas tables.

## Browser modules

Extract the archive under your site's static directory and keep the whole `package/` tree intact, including `_build/`. Serve it over HTTPS or localhost with JavaScript MIME types for `.mjs` and `.js`. Use an explicit module URL in a plain browser page.

```html
<script type="module">
  import { evaluateBatch, fields } from '/package/index.mjs'
  const values = await evaluateBatch(Float64Array.of(35, 10, 1000, 30), { backend: 'js' })
  console.log(values[fields.indexOf('speed_m_s')])
</script>
```

Workers and Wasm assets must be served from the same origin. For Argo work off the main thread, use `new Worker(workerURL, { type: 'module' })` after importing `workerURL` from the same entry point.

See the [browser API guide (Chinese)](https://github.com/castiel-io/open-ocean-science-platform/blob/v0.1.0/docs/browser.md) for atlas inputs, catalogs, hydrography, series and study workflows. The [source](https://github.com/castiel-io/open-ocean-science-platform) is licensed under Apache-2.0. See [NOTICE](./NOTICE) for the bundled MoonBit Core attribution and third-party notices.

## Build from source

From the repository root, with the project's MoonBit toolchain, Node.js 24, npm and tar available, run the following commands. The build reads only the compiled engines and public runtime files. The tests unpack the archive, compare its contents with the sources and exercise the package as a consumer.

```sh
moon build browser/engine --target js --release --frozen
moon build bulk --target js --release --frozen
moon build bulk --target wasm-gc --release --frozen
node browser/package/build.mjs
node browser/package/test.mjs
```

The archive is written to `_build/platform/tethys-0.1.0.tgz`. For the real Argo test, append `--argo path/to/D5900400_001.nc` to the test command, using the file pinned in the [profile manifest](https://github.com/castiel-io/open-ocean-science-platform/blob/v0.1.0/browser/platform/data/profiles.json). To repeat the runtime checks in a local browser with Python Playwright and Edge, run `python browser/package/browser_test.py --argo path/to/D5900400_001.nc`.

## Numerical scope

For the 75-term seawater approximation, check the [TEOS-10 oceanographic funnel](https://www.teos-10.org/pubs/gsw/html/gsw_infunnel.html) when using unusual salinities, temperatures or pressures. Input bounds and agreement between JS and Wasm GC alone do not establish physical accuracy. The [source checks](https://github.com/castiel-io/open-ocean-science-platform/blob/main/docs/casts-and-paths.md) also compare with full Gibbs functions on pinned casts.

使用异常温盐或高压输入时，请先核对 75 项近似的建议适用域。双后端对得上只能说明实现一致。
