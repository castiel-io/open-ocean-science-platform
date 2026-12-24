import test from "node:test";
import assert from "node:assert/strict";
import {buildCache, openCache} from "./cache.mjs";

const header = "file,date,latitude,longitude,ocean,profiler_type,institution,date_update";
const file = (i, id = "12345") => "demo/" + id + "/profiles/D" + id + "_" + String(i).padStart(3, "0") + ".nc";
const row = (i, id = "12345", revision = 0) =>
  [file(i, id), i % 5 ? "20240229120000" : "", 0, revision ? 181 : 179, "P", "123", "XX",
    "2024040100" + String(revision).padStart(4, "0")].join(",");
const cacheFile = rows => buildCache(new Blob([[header, ...rows].join("\n")]));
const bytes = async blob => new Uint8Array(await blob.arrayBuffer());

test("read only addressed floats, save a patch, replay it and keep the original", async () => {
  const first = row(1), skip = row(1, "0012345"), last = row(2);
  const input = await cacheFile([first, skip, last]);
  const reads = [];
  class LoggedBlob extends Blob {
    slice(start, end) {
      const chunk = super.slice(start, end);
      const read = chunk.arrayBuffer.bind(chunk);
      chunk.arrayBuffer = () => {
        reads.push([start, end]);
        return read();
      };
      return chunk;
    }
  }
  const base = await openCache(new LoggedBlob([input]));
  reads.length = 0;
  const changes = {upsert: [row(1, "12345", 1), row(3)], remove: [file(2)]};
  const {file: updated, patch, ...stats} = await base.update(changes);
  assert.deepEqual(stats, {scanned: 2, replaced: 1, inserted: 1, removed: 1, unchanged: 0});
  const end = first.length + 1, begin = end + skip.length + 1;
  assert.deepEqual(reads, [[0, end], [begin, begin + last.length + 1]]);
  const next = await openCache(updated);
  const original = await base.query();
  assert.equal(original[1].lon, 179);
  assert.equal(original.at(-1).file, file(2));
  const after = await next.query();
  assert.equal(after[1].lon, -179);
  assert.deepEqual(after.slice(1).map(o => o.file), [file(1), file(1, "0012345"), file(3)]);
  assert.deepEqual(await bytes((await base.update(patch)).file), await bytes(updated));
  await assert.rejects(next.update(patch), /Wrong base/);
  const damaged = (await patch.text()).replace("181", "182");
  await assert.rejects(base.update(new Blob([damaged])), /Damaged/);
  const identity = await next.update({upsert: changes.upsert});
  assert.equal(identity.unchanged, 2);
  assert.deepEqual(await bytes(identity.file), await bytes(updated));
  reads.length = 0;
  const added = await base.update({upsert: [row(8, "54321")]});
  assert.equal(added.scanned, 0);
  assert.deepEqual(reads, []);
  assert.equal((await openCache(added.file)).total, 4);
});

test("successive mixed edits agree with full rebuilds across block boundaries and ties", async () => {
  const rows = new Map();
  for (let i = 0; i < 100; i++) rows.set(file(i), row(i));
  let current = await openCache(await cacheFile(rows.values()));
  for (let i = 1; i <= 8; i++) {
    const updates = [
      [file(i * 10), row(i * 10, "12345", i)],
      [file(i * 10 + 1), row(i * 10 + 1, "12345", i)],
      [file(100 + i), row(100 + i)],
      [file(i, "76543"), row(i, "76543")],
      [file(3), row(3)]
    ];
    const remove = [file(i * 10 + 2), file(i * 10 + 3)];
    const result = await current.update({upsert: updates.map(p => p[1]), remove});
    assert.deepEqual([result.inserted, result.replaced, result.removed, result.unchanged], [2, 2, 2, 1]);
    for (const name of remove) rows.delete(name);
    for (const [name, record] of updates) rows.set(name, record);
    current = await openCache(result.file);
    const fresh = await openCache(await cacheFile(rows.values()));
    assert.equal(fresh.total, current.total);
    const normalize = data => data.map(({scanned, ...value}) => value);
    for (const options of [{}, {wmo: "12345", limit: 30}, {wmo: "76543", track: 1},
      {start: "2024-02-29"}, {"changed-from": "20240401000001"},
      {box: "178,-2,-178,2"}, {near: "-179,0,1"}, {limit: 0}]) {
      assert.deepEqual(normalize(await current.query(options)), normalize(await fresh.query(options)));
    }
  }
});

test("reject invalid operations, malformed patches and damaged payloads without changing the base", async () => {
  const source = await cacheFile([row(1, "12345", 1)]);
  const base = await openCache(source);
  for (const bad of [
    {}, null, [], {remove: "path"}, {delete: [file(1)]}, {upsert: [null]},
    {upsert: [row(1)]}, {upsert: [row(1, "12345", 1).replace("181", "182")]},
    {upsert: [row(2) + "\n"]}, {upsert: [row(2) + "é"]}, {upsert: [row(2), row(2)]},
    {upsert: [row(2)], remove: [file(2)]}, {remove: [file(2)]},
    {remove: ["../" + file(1)]}, {upsert: new Array(4097)},
    {upsert: ["x".repeat(4097)]}, {upsert: Array(1025).fill("x".repeat(4096))},
    new Blob(), new Blob([Uint8Array.of(255)]), new Blob(["{}"]), new Blob(["["])
  ]) await assert.rejects(base.update(bad));
  const damaged = await openCache(new Blob(["X", source.slice(1)]));
  await assert.rejects(damaged.update({remove: [file(1)]}), /Damaged/);
  assert.equal((await base.query())[1].file, file(1));
});

test("the Worker activates a new snapshot only after a successful update", async () => {
  const pending = new Map();
  let seq = 0;
  globalThis.self = {postMessage: message => pending.get(message.id)(message)};
  try {
    await import("./worker.mjs");
    function request(cache, args) {
      const id = ++seq;
      return new Promise(resolve => {
        pending.set(id, resolve);
        self.onmessage({data: {id, cache, ...args}});
      });
    }
    const source = await cacheFile([row(1)]);
    assert.equal((await request("update", {changes: {remove: [file(1)]}})).ok, false);
    assert.equal((await request("open", {file: source})).ok, true);
    const [ok, bad, query] = await Promise.all([
      request("update", {changes: {upsert: [row(2)]}}),
      request("update", {changes: {remove: [file(1), file(5)]}}),
      request("query")
    ]);
    assert.equal(ok.rows[0].total, 2);
    assert.equal(bad.ok, false);
    assert.equal(query.rows[0].matched, 2);
    await request("open", {file: source});
    const replay = await request("update", {changes: ok.rows[0].patch});
    assert.equal(replay.rows[0].inserted, 1);
    assert.deepEqual((await request("query")).rows, query.rows);
    await request("clear");
  } finally {
    delete globalThis.self;
  }
});
