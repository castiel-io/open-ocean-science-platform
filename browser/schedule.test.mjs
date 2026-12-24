import test from "node:test";
import assert from "node:assert/strict";
import { surface } from "./surface.mjs";

const view = {op: "view", origin_m: [12000000, 0, 0], direction: [-1, 0, 0],
  up: [0, 0, 1], fov_y_deg: 55, width: 1280, height: 720, tile_px: 180};
const cold = {op: "schedule", view, capacity: 96, max_loads: 4, max_pending: 6,
  resident: [], pending: []};
const key = t => [t.level, t.x, t.y].join("/");
const keys = xs => xs.map(key).sort();

function check(req) {
  const frame = surface(req);
  assert.equal(frame.kind, "schedule");
  const {keep, evict, load, wait, cancel, coverage} = frame;
  assert.ok(load.length <= req.max_loads && wait.length + load.length <= req.max_pending);
  assert.equal(frame.used, keep.length + load.length + wait.length);
  assert.ok(frame.used <= req.capacity && coverage.length <= Math.floor(req.capacity / 2));
  assert.deepEqual(keys([...keep, ...evict]), keys(req.resident));
  assert.deepEqual(keys([...wait, ...cancel]), keys(req.pending));
  const union = [...keep, ...evict, ...wait, ...cancel, ...load];
  assert.equal(new Set(keys(union)).size, union.length);
  const pinned = new Set(keys(keep));
  const resident = new Set(keys(req.resident));
  for (const {tile, source} of coverage) {
    let t = tile;
    while (!resident.has(key(t)) && t.level > 0) {
      t = {level: t.level - 1, x: t.x >> 1, y: t.y >> 1};
    }
    assert.deepEqual(source, resident.has(key(t)) ? t : null);
    if (source) assert.ok(pinned.has(key(source)));
  }
  assert.equal(frame.covered, coverage.filter(c => c.source).length);
  assert.equal(frame.exact, coverage.filter(c => c.source?.level === c.tile.level).length);
  return frame;
}

test("budgeted loading converges, reuses in-flight requests and releases stale work", () => {
  let req = cold;
  let frame = check(req);
  assert.ok(frame.load.length && frame.load.every(t => t.level === 0));
  assert.equal(frame.covered, 0);
  const reversed = {...view, direction: [1, 0, 0]};
  const away = check({...req, view: reversed, pending: frame.load});
  assert.deepEqual(away.cancel, frame.load);
  assert.equal(away.coverage.length, 0);
  let reused = 0;
  for (let i = 0; i < 30 && frame.exact < frame.coverage.length; ++i) {
    const pending = [...frame.wait, ...frame.load];
    req = {...req, pending: pending.slice(3), resident: [...pending.slice(0, 3), ...frame.keep]};
    frame = check(req);
    reused += frame.wait.length;
  }
  assert.ok(reused > 0 && frame.exact > 0);
  assert.equal(frame.exact, frame.coverage.length);
  assert.equal(frame.load.length + frame.wait.length + frame.queued, 0);
  const small = check({...req, capacity: 17});
  assert.ok(small.evict.length > 0);
  assert.deepEqual(check(cold), surface(cold));
});

test("cache keys, view and limits are checked even when loading is paused", () => {
  const t = {level: 0, x: 0, y: 0};
  assert.equal(check({...cold, max_loads: 0}).load.length, 0);
  for (const invalid of [
    {resident: [t, t]}, {resident: [t], pending: [t]}, {pending: [{...t, x: 1.5}]},
    {view: {...view, op: "tile"}}, {view: {...view, max_tiles: 1025}},
    {capacity: 15}, {capacity: 2049}, {max_loads: -1}, {max_pending: 129},
    {resident: Array.from({length: 2049}, (_, x) => ({level: 10, x, y: 0}))},
  ]) assert.throws(() => surface({...cold, ...invalid, max_loads: invalid.max_loads ?? 0}));
});
