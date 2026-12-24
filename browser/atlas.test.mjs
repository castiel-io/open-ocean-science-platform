import test from "node:test";
import assert from "node:assert/strict";
import {analyze, openAtlas} from "./argo.mjs";
import {openProfileAtlas, runBatch} from "../_build/js/release/build/browser/engine/engine.js";

test("opening a session requires two verified local headers", async () => {
  const invalid = new Blob(["not an atlas"]);
  for (const value of [undefined, {}, {grid: invalid}, {boundaries: invalid},
    {grid: invalid, boundaries: invalid}, {grid: new Blob(), boundaries: invalid}]) {
    await assert.rejects(openAtlas(value), /nonempty|header/);
  }
  await assert.rejects(analyze({files: [invalid], compare: true}), /atlas/);
});

// Exercise the numeric parser and the retained MoonBit callable in isolation.
// These synthetic vectors do not represent observations or pass header verification.
test("a parsed atlas can handle repeated rejected batches without leaking results", async () => {
  function vector(name, n, at = i => i) {
    const values = Array.from({length: n}, (_, i) => at(i));
    return name + "[" + n + "]={" + values.join(",") + "}";
  }
  const grid = ["3.06.16", vector("longs_ref", 91, i => i * 4),
    vector("lats_ref", 45, i => i * 4 - 86), vector("p_ref", 45),
    vector("ndepth_ref", 4095, () => 2), vector("saar_ref", 184275, () => 0)].join("\n");
  const boundaries = ["longs_pan", "lats_pan", "yb_left", "xb_left", "yb_right", "xb_right"]
    .map((name, i) => vector(name, [6, 6, 3, 3, 2, 2][i])).join("\n");
  await assert.rejects(openAtlas({grid: new Blob([grid]), boundaries: new Blob([boundaries])}), /header/);
  let run;
  assert.equal(openProfileAtlas(grid, "truncated", () => assert.fail()), false);
  assert.equal(openProfileAtlas(grid, boundaries, f => { run = f; }), true);
  const files = [new Uint8Array([1, 2, 3])];
  for (const args of [[false, false, "", "", "361"], [true, true, "10", "", ""]]) {
    const emit = () => assert.fail("unexpected row");
    const error = run(files, ...args, emit);
    assert.ok(error);
    assert.equal(error, runBatch(files, grid, boundaries, ...args, emit));
  }
});

test("the Worker rejects missing and malformed sessions without setting a default", async () => {
  let answer;
  globalThis.self = {postMessage: m => answer(m)};
  try {
    await import("./worker.mjs");
    function send(data) {
      return new Promise(resolve => {
        answer = resolve;
        self.onmessage({data});
      });
    }
    const invalid = new Blob(["invalid"]);
    const files = [invalid];
    const open = await send({atlasSession: "open", atlas: {grid: invalid, boundaries: invalid}});
    assert.equal(open.ok, false);
    assert.match(open.error, /header/);
    assert.match((await send({atlasSession: "analyze", files})).error, /Open an atlas/);
    assert.match((await send({atlasSession: "unknown"})).error, /Unknown/);
    assert.deepEqual((await send({atlasSession: "clear"})).rows, []);
    assert.match((await send({files, science: true})).error, /requires an atlas/);
  } finally {
    delete globalThis.self;
  }
});
