// Ordered row-major doubles. An entire invocation succeeds or rejects.
// Each worker owns one independent MoonBit module and at most one chunk.
export const fields = Object.freeze([
  "ct_c", "rho_kg_m3", "sigma0_kg_m3", "speed_m_s", "alpha", "beta", "depth_m"
]);

const workerURL = new URL("./bulk-worker.mjs", import.meta.url);
const wasmURL = new URL("../_build/wasm-gc/release/build/bulk/bulk.wasm", import.meta.url);
const node = typeof globalThis.Worker !== "function";

async function compile(signal) {
  let data;
  if (node) {
    const {readFile} = await import("node:fs/promises");
    data = await readFile(wasmURL, {signal});
  } else {
    const response = await fetch(wasmURL, {mode:"same-origin", signal});
    if (!response.ok) throw new Error("Cannot read the local science module.");
    data = await response.arrayBuffer();
  }
  return WebAssembly.compile(data);
}

function budget(value, limit) {
  return Number.isInteger(value) && value >= 1 && value <= limit;
}

// A pool owns one compiled module, up to four workers and a bounded
// collection of complete input/output pairs. Workers start on demand.
export function createBatchPool({
  backend = "wasm-gc", workers = 2, chunkRows = 1024,
  maxJobs = 8, maxRows = 262144
} = {}) {
  if (!["wasm-gc","js","checked"].includes(backend) ||
      !budget(workers,4) || !budget(chunkRows,4096) ||
      !budget(maxJobs,32) || !budget(maxRows,262144)) {
    throw new RangeError("Invalid science pool settings.");
  }

  const setup = new AbortController();
  const jobs = new Set();
  const waiting = [];
  const slots = [];
  let state = "open", closing, starting = false, startupTimer;
  let WorkerClass, module;
  let rows = 0, startedWorkers = 0, dispatchedChunks = 0;
  let completedJobs = 0, failedJobs = 0;

  function stats() {
    return {state,jobs:jobs.size,rows,workers:slots.length,
      busy:slots.filter(s=>s.chunk).length,startedWorkers,dispatchedChunks,completedJobs,failedJobs};
  }

  // A cancelled job may still have a small chunk in flight on each
  // worker. Keep those slots occupied until their tagged replies arrive.
  // Drop the large buffers and remove the job from the ready list now.
  function finish(job, ok, error) {
    if (!jobs.delete(job)) return;
    const at = waiting.indexOf(job);
    if (at !== -1) waiting.splice(at,1);
    rows -= job.count;
    job.signal?.removeEventListener("abort",job.abort);
    if (ok) {
      ++completedJobs;
      job.resolve(job.output);
    } else {
      ++failedJobs;
      job.reject(error);
    }
    job.data = job.output = job.resolve = job.reject = job.signal = job.abort = null;
  }

  function shutdown(reason) {
    if (state !== "open") return closing;
    state = "closing";
    clearTimeout(startupTimer);
    setup.abort();
    for (const job of jobs) finish(job,false,reason);
    const stops = slots.map(async slot => {
      clearTimeout(slot.timer);
      slot.chunk = null;
      await slot.worker.terminate();
    });
    closing = Promise.allSettled(stops).then(results => {
      slots.length = 0;
      WorkerClass = module = null;
      state = "closed";
      const failure = results.find(r=>r.status==="rejected");
      if (failure) throw failure.reason;
    });
    return closing;
  }

  function fail(error) {
    if (state === "open") {
      // Forward termination failures to the caller awaiting close().
      shutdown(error).catch(()=>{});
    }
  }

  function timeout() {
    fail(new Error("Science worker timeout."));
  }

  function send(slot, message, transfer=[]) {
    if (node) slot.worker.ref();
    slot.timer = setTimeout(timeout,60000);
    slot.worker.postMessage(message,transfer);
  }

  function receive(slot, msg) {
    if (state !== "open") return;
    clearTimeout(slot.timer);
    if (node) slot.worker.unref();
    try {
      if (!slot.ready) {
        if (msg?.id !== 0 || msg.ready !== true) {
          throw new Error(msg?.error || "Worker did not initialize.");
        }
        slot.ready = true;
      } else {
        const chunk = slot.chunk;
        if (!chunk || msg?.id !== chunk.id) throw new Error("Unexpected science reply.");
        slot.chunk = null;
        const {job,start,size} = chunk;
        if (msg.error) {
          if (!msg.invalid) throw new Error(msg.error);
          finish(job,false,new Error(msg.error));
        } else {
          if (msg.start !== start || !(msg.data instanceof Float64Array) ||
              msg.data.length !== size * fields.length) {
            throw new Error("Unexpected science chunk.");
          }
          if (jobs.has(job)) {
            job.output.set(msg.data,start * fields.length);
            job.finished += size;
            if (job.finished === job.count) finish(job,true);
          }
        }
      }
      schedule();
    } catch (error) {
      fail(error);
    }
  }

  function launch() {
    const worker = new WorkerClass(workerURL, node ? {execArgv:[]} : {type:"module"});
    const slot = {worker,ready:false,chunk:null,timer:null};
    slots.push(slot);
    ++startedWorkers;
    const unreadable = () => fail(new Error("Cannot deserialize science chunk."));
    if (node) {
      worker.on("message",msg=>receive(slot,msg));
      worker.on("messageerror",unreadable);
      worker.on("error",fail);
      worker.on("exit",()=>fail(new Error("Science worker exited early.")));
    } else {
      worker.onmessage = event => receive(slot,event.data);
      worker.onmessageerror = unreadable;
      worker.onerror = event => fail(new Error(event.message || "Science worker failed."));
    }
    send(slot,{id:0,backend,module});
  }

  async function initialize() {
    starting = true;
    startupTimer = setTimeout(timeout,60000);
    try {
      const [ctor,compiled] = await Promise.all([
        node ? import("node:worker_threads").then(m=>m.Worker) : Worker,
        backend === "js" ? undefined : compile(setup.signal)
      ]);
      if (state !== "open") return;
      WorkerClass = ctor;
      module = compiled;
      schedule();
    } catch (error) {
      fail(error);
    } finally {
      clearTimeout(startupTimer);
    }
  }

  // Round-robin by chunk. Large jobs can occupy all idle workers, but
  // do not reserve future slots ahead of newly submitted jobs.
  function schedule() {
    if (state !== "open" || !waiting.length) return;
    if (!WorkerClass) {
      if (!starting) void initialize();
      return;
    }
    try {
      for (const slot of slots) {
        if (!waiting.length) return;
        if (!slot.ready || slot.chunk) continue;
        const job = waiting.shift();
        const start = job.cursor;
        const size = Math.min(chunkRows, job.count-start);
        job.cursor += size;
        if (job.cursor < job.count) waiting.push(job);
        const id = ++dispatchedChunks;
        slot.chunk = {job,id,start,size};
        const data = job.data.slice(4*start,4*job.cursor);
        send(slot,{id,start,rows:data},[data.buffer]);
      }
      let need = waiting.reduce((n,j)=>n+Math.ceil((j.count-j.cursor)/chunkRows),0);
      for (const slot of slots) if (!slot.ready) --need;
      while (slots.length < workers && need-- > 0) launch();
    } catch (error) {
      fail(error);
    }
  }

  async function evaluate(input,{signal}={}) {
    if (state !== "open") throw new Error("Science pool is closed.");
    if (!(input instanceof Float64Array) || !(input.buffer instanceof ArrayBuffer) ||
        !input.length || input.length % 4 || input.length > 262144 * 4) {
      throw new TypeError("Expected 1 to 262144 rows of four Float64 values.");
    }
    const count = input.length / 4;
    if (Math.ceil(count/chunkRows) > 2048) throw new RangeError("Too many science chunks.");
    if (signal !== undefined && !(signal instanceof AbortSignal)) {
      throw new TypeError("Expected an AbortSignal.");
    }
    signal?.throwIfAborted();
    if (jobs.size >= maxJobs || count > maxRows - rows) {
      throw new RangeError("Science pool capacity exceeded.");
    }
    // Snapshot subarrays synchronously, only after admission checks.
    const data = new Float64Array(input);
    const output = new Float64Array(count * fields.length);
    return new Promise((resolve,reject) => {
      const job = {data,output,count,signal,resolve,reject,cursor:0,finished:0};
      job.abort = () => finish(job,false,signal.reason);
      signal?.addEventListener("abort",job.abort,{once:true});
      rows += count;
      jobs.add(job);
      waiting.push(job);
      schedule();
    });
  }

  function close() {
    return shutdown(new DOMException("Science pool closed.","AbortError"));
  }

  return Object.freeze({evaluate,stats,close});
}

// Preserve the one-shot API, including termination before settlement.
export async function evaluateBatch(input, {
  backend = "wasm-gc", workers = 2, chunkRows = 1024, signal
} = {}) {
  const pool = createBatchPool({backend,workers,chunkRows,maxJobs:1});
  try {
    return await pool.evaluate(input,{signal});
  } finally {
    await pool.close();
  }
}
