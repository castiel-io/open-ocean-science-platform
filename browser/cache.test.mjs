import test from "node:test";
import assert from "node:assert/strict";
import { gzipSync } from "node:zlib";
import { buildCache, openCache } from "./cache.mjs";
import { buildGrid, search } from "./catalog.mjs";

const header = "file,date,latitude,longitude,ocean,profiler_type,institution,date_update";
const text = [
  header,
  "demo/12345/profiles/D12345_001.nc,20240229235959,0,179,P,123,XX,20240401120000",
  "demo/67890/profiles/R67890_000D.nc,20230101000000,1,181,P,123,XX,20230301120000",
  "demo/12345/profiles/D12345_002.nc,20240229235959,1,-179,P,123,XX,20240501120000"
].join("\r\n");

test("build through a writable stream, reopen, and read only selected spans", async () => {
  const index = new Blob([gzipSync(text)]);
  const parts = [];
  let closed = false;
  const sink = new WritableStream({
    write(chunk) { parts.push(chunk); },
    close() { closed = true; }
  });
  await buildCache(index, sink);
  assert.equal(closed, true);
  assert.equal(sink.locked, false);
  const reads = [];
  class LoggedBlob extends Blob {
    slice(start, end) {
      reads.push([start, end]);
      return super.slice(start, end);
    }
  }
  const cache = await openCache(new LoggedBlob(parts));
  assert.equal(cache.total, 3);
  assert.equal(cache.blocks, 3);
  assert.equal(reads.length, 2);
  const [empty] = await cache.query({wmo: "77777"});
  assert.equal(empty.scanned, 0);
  assert.equal(reads.length, 2);
  const options = {wmo: "12345", start: "2024-02-29", limit: 1};
  const [summary, first] = await cache.query(options);
  assert.equal(summary.scanned, 2);
  assert.equal(summary.matched, 2);
  assert.equal(first.cycle, 1);
  assert.equal(reads.length, 4);
  assert.ok(reads[2][1] < reads[3][0]);
  const [full, match] = await Promise.all([cache.query(), cache.query({direction: "D"})]);
  assert.deepEqual(full, await search({index}));
  assert.equal(match[1].lon, -179);
  assert.equal(match[1].wrapped, true);
  await assert.rejects(cache.query({wom: "12345"}));
});

test("file corruption fails at open or on first read of the damaged block", async () => {
  const saved = await buildCache(new Blob([text]));
  const raw = new Uint8Array(await saved.arrayBuffer());
  function damage(offset) {
    const bytes = raw.slice();
    bytes[offset] ^= 1;
    return new Blob([bytes]);
  }
  for (const file of [saved.slice(1), saved.slice(0, -1), damage(raw.length - 16),
      damage(raw.length - 17), damage(raw.length - 1)]) {
    await assert.rejects(openCache(file));
  }
  const broken = await openCache(damage(20));
  await assert.rejects(broken.query(), /block/);
  const [good] = await broken.query({wmo: "67890"});
  assert.equal(good.scanned, 1);
  assert.equal(good.matched, 1);
  const empty = await openCache(await buildCache(new Blob([header])));
  assert.equal(empty.total, 0);
  assert.equal((await empty.query())[0].matched, 0);
});

test("cancel the destination on input errors and propagate write failures", async () => {
  let aborted = false;
  const sink = new WritableStream({
    abort() { aborted = true; }
  });
  await assert.rejects(buildCache(new Blob([text, "\nbad"]), sink));
  assert.equal(aborted, true);
  assert.equal(sink.locked, false);
  const failed = new WritableStream({write() { throw new Error("storage full"); }});
  await assert.rejects(buildCache(new Blob([text]), failed), /storage full/);
  assert.equal(failed.locked, false);
});

test("track records and segment breaks agree in the stream and cache", async () => {
  const index = new Blob([text.replace("002.nc,20240229235959", "002.nc,20240301000000")]);
  const options = {track: 1, wmo: "12345"};
  const cache = await openCache(await buildCache(index));
  const rows = await cache.query(options);
  const direct = await search({index, options});
  assert.deepEqual(rows.slice(0, -1), direct.slice(0, -1));
  assert.equal(rows[1].leg.elapsed_s, 1);
  assert.equal(rows[1].unwrapped_lon, 181);
  assert.equal(rows.at(-1).links, 1);
  await assert.rejects(cache.query({...options, limit: 1}));
});

test("nearest queries rank before truncation across streams, grids and cached spans", async () => {
  const index = new Blob([gzipSync(text)]);
  const cache = await openCache(await buildCache(index));
  const grid = await buildGrid(index);
  const options = {near: "-179,1,300", order: "distance", limit: 1};
  const rows = await search({index, options});
  assert.deepEqual(rows[0], {kind: "catalog", scanned: 3, matched: 3, returned: 1,
    order: "distance", truncated: true});
  assert.equal(rows[1].distance_km, 0);
  assert.equal(rows[1].cycle, 2);
  assert.deepEqual(grid.query(options), rows);
  assert.deepEqual(await cache.query(options), rows);
  const [zero] = await cache.query({...options, limit: 0});
  assert.deepEqual(zero, {...rows[0], returned: 0});
  const [empty] = grid.query({...options, near: "0,0,0"});
  assert.equal(empty.matched, 0);
  assert.equal(empty.truncated, false);
  assert.throws(() => grid.query({order: "distance"}));
  await assert.rejects(cache.query({...options, order: "typo"}));
  await assert.rejects(search({index, options: {...options, track: 1, wmo: "12345"}}));
});
