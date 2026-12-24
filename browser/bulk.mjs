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

// Each request uses its own workers. A single failure stops scheduling
// immediately, and all workers are terminated before settling the promise.
export async function evaluateBatch(input, {
  backend = "wasm-gc", workers = 2, chunkRows = 1024, signal
} = {}) {
  if (!(input instanceof Float64Array) || !(input.buffer instanceof ArrayBuffer) ||
      !input.length || input.length % 4 || input.length > 262144 * 4) {
    throw new TypeError("Expected 1 to 262144 rows of four Float64 values.");
  }
  const count = input.length / 4;
  if (!["wasm-gc","js","checked"].includes(backend) ||
      !Number.isInteger(workers) || workers < 1 || workers > 4 ||
      !Number.isInteger(chunkRows) || chunkRows < 1 || chunkRows > 4096 ||
      Math.ceil(count / chunkRows) > 2048) {
    throw new RangeError("Invalid backend, worker count or chunk budget.");
  }
  if (signal !== undefined && !(signal instanceof AbortSignal)) {
    throw new TypeError("Expected an AbortSignal.");
  }
  signal?.throwIfAborted();
  // Snapshot even a subarray before the first await. No caller buffer is detached.
  const data = new Float64Array(input);
  const WorkerClass = node ? (await import("node:worker_threads")).Worker : Worker;
  const module = backend === "js" ? undefined : await compile(signal);
  signal?.throwIfAborted();
  const output = new Float64Array(count * fields.length);
  const pool = [];
  const width = Math.min(workers,Math.ceil(count / chunkRows));
  let cursor = 0, finished = 0, done = false;
  let abort;
  try {
    await new Promise((resolve, reject) => {
      function fail(err) {
        if (done) return;
        done = true;
        reject(err);
      }
      abort = () => fail(signal.reason);
      signal?.addEventListener("abort",abort,{once:true});
      function launch() {
        const worker = new WorkerClass(workerURL, node ? {execArgv:[]} : {type:"module"});
        const record = {worker,timer:null};
        pool.push(record);
        let start = -1, size = 0;
        function send(msg, transfer=[]) {
          record.timer = setTimeout(() => fail(new Error("Science worker timeout.")),60000);
          worker.postMessage(msg,transfer);
        }
        function message(msg) {
          if (done) return;
          clearTimeout(record.timer);
          try {
            if (msg.error) throw new Error(msg.error);
            if (start < 0) {
              if (!msg.ready) throw new Error("Worker did not initialize.");
            } else {
              if (!size || msg.start !== start || !(msg.data instanceof Float64Array) ||
                  msg.data.length !== size * fields.length) {
                throw new Error("Unexpected science chunk.");
              }
              output.set(msg.data,start * fields.length);
              finished += size;
              size = 0;
              if (finished === count) {
                done = true;
                resolve();
                return;
              }
            }
            if (cursor >= count) return;
            start = cursor;
            size = Math.min(chunkRows,count - start);
            cursor += size;
            const rows = data.slice(4 * start,4 * cursor);
            send({start,rows},[rows.buffer]);
          } catch (error) {
            fail(error);
          }
        }
        const unreadable = () => fail(new Error("Cannot deserialize science chunk."));
        if (node) {
          worker.on("message",message);
          worker.on("messageerror",unreadable);
          worker.on("error",fail);
          worker.on("exit",() => fail(new Error("Science worker exited early.")));
        } else {
          worker.onmessage = event => message(event.data);
          worker.onmessageerror = unreadable;
          worker.onerror = event => fail(new Error(event.message || "Science worker failed."));
        }
        send({backend,module});
      }
      for (let i=0; i<width; ++i) launch();
    });
    return output;
  } finally {
    done = true;
    if (abort) signal?.removeEventListener("abort",abort);
    await Promise.all(pool.map(({worker,timer}) => {
      clearTimeout(timer);
      return worker.terminate();
    }));
  }
}
