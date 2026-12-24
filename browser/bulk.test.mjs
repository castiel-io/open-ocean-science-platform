import test from "node:test";
import assert from "node:assert/strict";
import {readFile} from "node:fs/promises";
import {evaluateBatch, fields} from "./bulk.mjs";

function input(count) {
  const data = new Float64Array(count * 4);
  for (let i=0; i<count; ++i) {
    data.set([34+i%19/10, 10+i%47/10, i%9000, i%171-85],i*4);
  }
  return data;
}

test("single-worker JS matches ordered parallel Wasm GC and checked output", async () => {
  const rows = input(8207);
  const original = rows.slice();
  const serial = await evaluateBatch(rows,{backend:"js",workers:1,chunkRows:4096});
  assert.equal(fields.length,7);
  const [parallel, checked] = await Promise.all([
    evaluateBatch(rows,{workers:4,chunkRows:257}),
    evaluateBatch(rows,{workers:3,chunkRows:1000,backend:"checked"})
  ]);
  assert.deepEqual(rows,original);
  assert.equal(serial.length,8207*7);
  assert.equal(serial[6],0);
  assert.ok(serial[13]>0 && serial[13]<1);
  for (let i=0; i<serial.length; ++i) {
    const tol = 1e-12 * Math.max(1,Math.abs(serial[i]));
    assert.ok(Math.abs(parallel[i]-serial[i])<=tol);
    assert.ok(Math.abs(checked[i]-serial[i])<=tol);
  }
});

test("a failed chunk rejects the call and never pollutes a concurrent or later call", async () => {
  const bad = input(600);
  bad[513*4+3] = -91;
  const good = input(7).subarray(4,12);
  const ok = evaluateBatch(good,{backend:"checked",chunkRows:1});
  good.fill(NaN);
  await assert.rejects(evaluateBatch(bad,{chunkRows:128,workers:2}),/row 513/);
  const expected = await ok;
  assert.equal(expected.length,14);
  const clean = input(7).subarray(4,12);
  assert.deepEqual(await evaluateBatch(clean),expected);
  clean[0] = NaN;
  await assert.rejects(evaluateBatch(clean,{backend:"js"}),/row 0/);
});

test("count, chunk, cancellation and memory guards", async () => {
  for (const bad of [[],new Float64Array(0),new Float64Array(3),new Float32Array(4),
    new Float64Array(262145*4),new Float64Array(new SharedArrayBuffer(32))]) {
    await assert.rejects(evaluateBatch(bad),TypeError);
  }
  for (const options of [{workers:0},{workers:1.5},{workers:5},{chunkRows:0},{chunkRows:4097},
    {backend:"other"},{chunkRows:1}]) {
    await assert.rejects(evaluateBatch(input(2049),options), RangeError);
  }
  const controller = new AbortController();
  const work = evaluateBatch(input(65536),{backend:"js",workers:2,chunkRows:64,signal:controller.signal});
  setImmediate(()=>controller.abort());
  await assert.rejects(work,{name:"AbortError"});
  await assert.rejects(evaluateBatch(input(1),{signal:controller.signal}),{name:"AbortError"});
  assert.equal((await evaluateBatch(input(1))).length,7);
});

test("maximum input round-trips the first and last records", async () => {
  const data = input(262144);
  const values = await evaluateBatch(data,{workers:4,chunkRows:4096});
  assert.equal(values.length,262144*7);
  for (const row of [0,262143]) {
    const single = await evaluateBatch(data.subarray(row*4,row*4+4));
    assert.deepEqual(values.subarray(row*7,row*7+7),single);
  }
});

test("bounded Wasm GC exports hide uncommitted, invalid and released fields", async () => {
  const data = await readFile(new URL("../_build/wasm-gc/release/build/bulk/bulk.wasm",import.meta.url));
  const module = await WebAssembly.compile(data);
  assert.deepEqual(WebAssembly.Module.imports(module),[]);
  const kernel = (await WebAssembly.instantiate(module)).exports;
  assert.equal(kernel.openBatch(4097),0);
  assert.equal(kernel.openBatch(1),1);
  assert.equal(kernel.appendSample(35,15,10,0),1);
  assert.ok(Number.isNaN(kernel.fieldValue(0)));
  assert.equal(kernel.solveBatch(),1);
  assert.ok(Number.isFinite(kernel.fieldValue(0)));
  assert.ok(Number.isNaN(kernel.fieldValue(-1)) && Number.isNaN(kernel.fieldValue(7)));
  kernel.closeBatch();
  assert.ok(Number.isNaN(kernel.fieldValue(0)));
});
