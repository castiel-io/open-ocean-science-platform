import test from "node:test";
import assert from "node:assert/strict";
import { gzipSync } from "node:zlib";
import { analyzeHydro } from "./hydro.mjs";
import { surface } from "./surface.mjs";
import { analyzeSeries, checkTerrain } from "./environment.mjs";
import { analyze } from "./argo.mjs";
import { search, buildGrid } from "./catalog.mjs";

const text = [
  "file,date,latitude,longitude,ocean,profiler_type,institution,date_update",
  "demo/12345/profiles/D12345_001.nc,20240301000000,0,179,P,123,XX,20240401120000",
  "demo/12345/profiles/R12345_000D.nc,20240229235959,1,181,P,123,XX,20240401120000"
].join("\r\n");

test("plain and compressed indexes give the same chronological results", async () => {
  const index = new Blob([text]);
  const compressed = new Blob([gzipSync(text)]);
  const options = {box: "170,-2,-170,2", start: "2024-02-29"};
  const [a, b, c] = await Promise.all([
    search({index, options}),
    search({index: compressed, options}),
    search({index, options: {direction: "D", cycle: 0, limit: 0}})
  ]);
  assert.deepEqual(a, b);
  assert.deepEqual(a.slice(1).map(x => x.cycle), [0, 1]);
  assert.equal(a[1].lon, -179);
  assert.equal(a[1].wrapped, true);
  assert.deepEqual(c, [{kind: "catalog", scanned: 2, matched: 1, returned: 0}]);
});

test("a malformed tail fails the batch without affecting the next query", async () => {
  for (const data of [text + "\ninvalid", gzipSync(text).subarray(0, -3)]) {
    await assert.rejects(search({index: new Blob([data])}));
  }
  const index = new Blob([text]);
  await assert.rejects(search({index, options: {wom: "12345"}}));
  const rows = await search({index, options: {wmo: "12345", limit: 1}});
  assert.equal(rows[0].matched, 2);
  assert.equal(rows.length, 2);
});

test("profile and hydro batches enforce the same file limits before reading", async () => {
  const file = new Blob(["sample"]);
  for (const files of [undefined, [], Array(33).fill(file)]) {
    await assert.rejects(analyze({files}), /1 to 32/);
    await assert.rejects(analyzeHydro({files, atlas: {}}), /1 to 32/);
  }
  await assert.rejects(analyzeHydro({files: [file]}), /atlas/);
});

test("profile input never falls back to a default salinity atlas", async () => {
  const files = [new Blob(["invalid"])];
  await assert.rejects(analyze({files}), /validation/);
  await assert.rejects(analyze({files, science: true}), /atlas/);
  for (const bearing of [-1, 361, null, Infinity, "90"]) {
    await assert.rejects(analyze({files, bearing}), /bearing/);
  }
  await assert.rejects(analyze({files, bearing: 0}), /atlas/);
  await assert.rejects(analyze({files, depths: [10]}), /atlas/);
  await assert.rejects(analyze({files, atlas: {grid: files[0], boundaries: files[0]}}), /header/);
});

test("a reusable grid reports immutable counts and supports independent queries", async () => {
  const index = new Blob([gzipSync(text)]);
  const grid = await buildGrid(index);
  assert.equal(grid.total, 2);
  assert.equal(grid.unlocated, 0);
  assert.equal(grid.counts.length, 36 * 72);
  assert.equal(grid.counts[18 * 72], 1);
  assert.equal(grid.counts[18 * 72 + 71], 1);
  assert.throws(() => { grid.counts[0] = 1; });
  assert.throws(() => grid.query({wom: "12345"}));
  assert.equal(grid.query({box: "20,30,40,50"})[0].scanned, 0);
  await assert.rejects(buildGrid(new Blob([text + "\nbad"])));
  assert.deepEqual(grid.query(), await search({index}));
  assert.equal(grid.query({near: "179,0,0"})[1].cycle, 1);
});

test("series input is bounded and a late error cannot yield partial records", async () => {
  const csv = "period_s,depth_m,height_m\n8,30,2\n";
  const data = {series: "waves", files: [new Blob([csv])]};
  const [summary] = await analyzeSeries(data);
  const rows = await analyzeSeries({...data, detail: true});
  assert.deepEqual(summary, rows[0]);
  assert.equal(rows.length, 2);
  assert.equal(rows[1].kind, "regular_wave");
  assert.equal(rows[1].flux_w_m, summary.mean_flux_w_m);
  for (const file of [new Blob([csv + "bad"]), new Uint8Array([255]),
      new Uint8Array(8388609), new ArrayBuffer(0)]) {
    await assert.rejects(analyzeSeries({...data, files: [file]}));
  }
  await assert.rejects(analyzeSeries({...data, detail: 1}));
  await assert.rejects(analyzeSeries({...data, series: "enso"}));
  await assert.rejects(analyzeSeries({...data, series: "other"}));
});

test("empty terrain attachments cannot silently become absent", async () => {
  const file = new Blob(["bad"]);
  await assert.rejects(checkTerrain({file, coast: new Blob()}), /nonempty/);
  await assert.rejects(checkTerrain({file, etopo: new Uint8Array(65537)}), /65536/);
  await assert.rejects(checkTerrain({file, coast: file}), /coastline/);
  await assert.rejects(checkTerrain({file}), /Argo/);
});

test("surface operations agree on the seam and preserve holes", () => {
  const tile = lon => surface({op: "tile", level: 4, lon, lat: -2});
  assert.deepEqual(tile(180), tile(-180));
  const ray = {op: "sphere", origin_m: [7000000, 0, 0], direction: [-1, 0, 0]};
  assert.equal(surface(ray).hit.distance_m, 629000);
  assert.equal(surface({...ray, direction: [1, 0, 0]}).hit, null);
  const mesh = {op: "mesh", level: 4, x: 1, y: 3, n: 3, heights_m: Array(9).fill(-300)};
  mesh.heights_m[4] = null;
  assert.equal(surface(mesh).sample_indices[4], -1);
  mesh.heights_m[4] = NaN;
  assert.throws(() => surface(mesh), /finite/);
});

test("wave events use valid observation times and exclude regular-wave CSV", async () => {
  const station = new Blob([[
    "#YY MM DD hh mm WDIR WSPD GST WVHT DPD APD MWD PRES ATMP WTMP DEWP VIS TIDE",
    "#yr mo dy hr mn degT m/s m/s m sec sec degT hPa degC degC degC mi ft",
    ...[["00 00", 4], ["00 10", 99], ["00 30", 4], ["01 10", 4]].map(
      ([time, height]) => "2024 03 01 " + time + " 1 1 1 " + height + " 99 99 999 1 1 1 1 1 1"
    )
  ].join("\n")]);
  const request = {series: "wave-events", files: [station]};
  const rows = await analyzeSeries({...request, detail: true});
  assert.deepEqual(await analyzeSeries(request), [rows[0]]);
  assert.equal(rows[0].valid_count, 3);
  assert.equal(rows[0].threshold_m, 4);
  assert.deepEqual(rows.slice(1).map(row => row.span_min), [30, 0]);
  await assert.rejects(analyzeSeries({...request, files: [station, station]}));
  const csv = new Blob(["period_s,depth_m,height_m\n10,20,0.1"]);
  await assert.rejects(analyzeSeries({...request, files: [csv]}));
});
