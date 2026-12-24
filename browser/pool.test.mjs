import test from "node:test";
import assert from "node:assert/strict";
import {getEventListeners} from "node:events";
import {createBatchPool, evaluateBatch} from "./bulk.mjs";

function input(n, salt=35) {
  const values = new Float64Array(4*n);
  for (let i=0;i<n;++i) values.set([salt,i%17,100+i%500,i%165-80],4*i);
  return values;
}

test("a persistent pool reuses its modules and preserves each job's input order", async () => {
  const pool = createBatchPool({backend:"checked",workers:3,chunkRows:7});
  assert.equal(pool.stats().workers,0);
  try {
    const batches = [input(400,30),input(81),input(1,32),input(211)];
    const expected = await evaluateBatch(Float64Array.from(batches.flatMap(x=>Array.from(x))),
      {backend:"js",workers:1});
    for (let cycle=0;cycle<4;++cycle) {
      const jobs = batches.map(data=>{
        const copy = data.slice();
        const task = pool.evaluate(copy);
        copy.fill(NaN);
        return task;
      });
      assert.equal(pool.stats().jobs,4);
      const values = await Promise.all(jobs);
      let k=0;
      for (const row of values) {
        for (const v of row) {
          assert.ok(Math.abs(v-expected[k])<=1e-12*Math.max(1,Math.abs(expected[k])));
          ++k;
        }
      }
      assert.equal(k,expected.length);
      assert.equal(pool.stats().startedWorkers,3);
      assert.equal(pool.stats().rows,0);
    }
    assert.equal(pool.stats().completedJobs,16);
  } finally {
    await pool.close();
  }
  assert.equal(pool.stats().state,"closed");
  assert.equal(pool.stats().workers,0);
});

test("row and job caps apply before admission and are released on queued cancellation", async () => {
  for (const bad of [{maxRows:0},{maxRows:262145},{maxJobs:1.1},{maxJobs:33}]) {
    assert.throws(()=>createBatchPool(bad), RangeError);
  }
  const pool = createBatchPool({workers:1,chunkRows:1,maxRows:21,maxJobs:2});
  const controller = new AbortController();
  const {signal} = controller;
  try {
    const first = pool.evaluate(input(10));
    const second = pool.evaluate(input(10),{signal});
    const blocked = pool.evaluate(input(1));
    controller.abort();
    const tooMany = pool.evaluate(input(12));
    assert.equal(pool.stats().rows,10);
    const next = pool.evaluate(input(11));
    await Promise.all([assert.rejects(blocked,/capacity/),assert.rejects(tooMany,/capacity/),
      assert.rejects(second,{name:"AbortError"}),first,next]);
    assert.equal(getEventListeners(signal,"abort").length,0);
    assert.equal(pool.stats().completedJobs,2);
    assert.equal(pool.stats().failedJobs,1);
    assert.equal(pool.stats().rows,0);
  } finally {
    await pool.close();
  }
});

test("the chunk rotation lets a small job finish before a large one", async () => {
  const pool = createBatchPool({backend:"js",workers:1,chunkRows:4});
  try {
    const sequence = [];
    const a = pool.evaluate(input(400)).then(()=>sequence.push("large"));
    const b = pool.evaluate(input(1)).then(()=>sequence.push("small"));
    await Promise.all([a,b]);
    assert.deepEqual(sequence,["small","large"]);
    assert.equal(pool.stats().dispatchedChunks,101);
  } finally {
    await pool.close();
  }
});

test("late replies from cancelled or invalid work cannot overwrite another job", async () => {
  const pool = createBatchPool({workers:2,chunkRows:64,backend:"checked"});
  const ctrl = new AbortController();
  try {
    const expected = await pool.evaluate(input(3000));
    const task = pool.evaluate(input(10000,34),{signal:ctrl.signal});
    assert.ok(pool.stats().busy>0);
    ctrl.abort();
    const bad = input(133);
    bad[127*4+3] = 92;
    const damaged = pool.evaluate(bad);
    const valid = pool.evaluate(input(3000));
    await Promise.all([assert.rejects(task,{name:"AbortError"}),assert.rejects(damaged,/row 127/),
      valid.then(x=>assert.deepEqual(x,expected))]);
    assert.deepEqual(await pool.evaluate(input(3000)),expected);
    assert.equal(pool.stats().startedWorkers,2);
    assert.equal(pool.stats().failedJobs,2);
    assert.equal(pool.stats().jobs,0);
  } finally {
    await pool.close();
  }
});

test("closing during startup or processing aborts all jobs and is idempotent", async () => {
  for (const warm of [false,true]) {
    const pool = createBatchPool({workers:2,chunkRows:128});
    const ctrl = new AbortController();
    if (warm) await pool.evaluate(input(257));
    const a = pool.evaluate(input(30000),{signal:ctrl.signal});
    const b = pool.evaluate(input(700));
    const released = pool.close();
    assert.equal(pool.close(),released);
    await Promise.all([released,assert.rejects(a,{name:"AbortError"}),
      assert.rejects(b,{name:"AbortError"}),assert.rejects(pool.evaluate(input(1)),/closed/)]);
    assert.equal(getEventListeners(ctrl.signal,"abort").length,0);
    assert.equal(pool.stats().state,"closed");
    assert.equal(pool.stats().workers,0);
    assert.equal(pool.stats().rows,0);
    assert.equal(pool.stats().startedWorkers,warm?2:0);
  }
});

test("a mismatched worker reply stops scheduling and releases the full pool", async () => {
  const previous = globalThis.Worker;
  let stopped = 0;
  globalThis.Worker = class {
    postMessage({id}) {
      queueMicrotask(()=>this.onmessage({data:id===0 ? {id,ready:true} : {id:id+1}}));
    }
    terminate() { ++stopped; }
  };
  try {
    const {createBatchPool} = await import("./bulk.mjs?protocol");
    const pool = createBatchPool({backend:"js",workers:2,chunkRows:1});
    const a = pool.evaluate(input(10));
    const b = pool.evaluate(input(10));
    await Promise.all([assert.rejects(a,/Unexpected/),assert.rejects(b,/Unexpected/)]);
    await pool.close();
    assert.equal(stopped,2);
    assert.equal(pool.stats().rows,0);
    await assert.rejects(pool.evaluate(input(1)),/closed/);
  } finally {
    if (previous === undefined) delete globalThis.Worker;
    else globalThis.Worker = previous;
  }
});

test("checked workers require agreement on the first invalid row", async t => {
  const previous = globalThis.self;
  const replies = [];
  const port = globalThis.self = {postMessage:msg=>replies.push(msg)};
  let result, count;
  const kernel = {
    openBatch:n=>(count=0,n), appendSample:()=>++count, solveBatch:()=>result,
    fieldValue:()=>0, closeBatch:()=>{}
  };
  t.mock.method(WebAssembly,"instantiate",async ()=>({exports:kernel}));
  try {
    await import("./bulk-worker.mjs?validity");
    await port.onmessage({data:{id:0,backend:"checked"}});
    assert.equal(replies.pop().ready,true);
    const good = input(2), bad = input(2);
    bad[7] = 94;
    for (const [code,rows] of [[-1,good],[2,bad],[-1,bad],[-2,bad]]) {
      result = code;
      await port.onmessage({data:{id:1,start:20,rows}});
      const reply = replies.pop();
      assert.equal(reply.invalid,code === -2);
      assert.match(reply.error,code === -2 ? /row 21/ : /Backend mismatch/);
    }
  } finally {
    if (previous === undefined) delete globalThis.self;
    else globalThis.self = previous;
  }
});
