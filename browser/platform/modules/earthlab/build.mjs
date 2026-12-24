import assert from "node:assert/strict";
import { compileLab, read, saveLab } from "../compile-labs.mjs";

const local = path => read(new URL(path, import.meta.url));
const { tide, sst, enso, heat, ice, levels } = JSON.parse(local("samples.json"));
assert.equal(sst.length, 14975);
assert.equal(Object.keys(tide).length, 4);
for (const hours of Object.values(tide)) assert.equal(hours.length, 67 * 24);
assert.deepEqual(enso.map(s => s.length), [922, 922]);
assert.deepEqual(heat.map(s => s.length), [21, 21]);
assert.equal(Object.keys(ice).length, 24);
assert.equal(levels.length, 1549);

// Reconstruct the numerical inputs consumed by the same parsers as the CLI.
const data = { tide, sst, enso, ice: {} };
data.heat = heat.map(layer => [
  "YEAR WO WOse NH NHse SH SHse",
  ...layer.map(([year, ...row]) => [year + ".500", ...row].join(" ")),
].join("\n"));
data.levels = ["decimal_year,gmsl_mm", ...levels.map(row => row.join(","))].join("\n");
for (const [key, rows] of Object.entries(ice)) {
  const [region, month] = key.split("_");
  data.ice[key] = [
    "year,mo,source_dataset,region,extent,area",
    ...rows.map(([year, extent, area, ids]) => {
      const codes = ids.map(n => "NSIDC-" + String(n).padStart(4, "0"));
      const src = codes.length === 2 ? '"' + codes.join(",") + '"' : codes[0] || "-9999";
      return [year, month, src, region, extent ?? -9999, area ?? -9999].join(",");
    }),
  ].join("\n");
}

const engine = compileLab("earthlab", ["waves", "tides", "climate", "series", "seaice", "sealevel"], {
  "lab/main.mbt": local("bridge.mbt"),
  "series/lab_season.mbt": local("season.mbt"),
});
saveLab(import.meta.url, [
  ";(function(){", '"use strict";',
  "const engine=" + engine + ";",
  "const data=" + JSON.stringify(data) + ";",
  local("labs.js"), "})();\n",
].join("\n"));
