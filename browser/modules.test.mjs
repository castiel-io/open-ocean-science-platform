import test from "node:test";
import assert from "node:assert/strict";
import { gzipSync } from "node:zlib";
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
