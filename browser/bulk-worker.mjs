// Private protocol of evaluateBatch. Worker initialization receives a
// compiled module once. Later messages transfer only the current rows.
const browser = typeof self !== "undefined";
const port = browser ? self : (await import("node:worker_threads")).parentPort;
let engine, reference;

function run(kernel, start, rows) {
  const count = rows.length / 4;
  try {
    if (kernel.openBatch(count) !== count) throw new Error("Invalid batch size.");
    for (let i=0; i<count; ++i) {
      const k = i * 4;
      if (kernel.appendSample(rows[k],rows[k+1],rows[k+2],rows[k+3]) !== i+1) {
        throw new Error("Invalid batch state.");
      }
    }
    const result = kernel.solveBatch();
    if (result < 0) throw new RangeError("Invalid seawater input at row "+(start-result-1)+".");
    if (result !== count) throw new Error("Incomplete calculation.");
    const output = new Float64Array(count * 7);
    for (let i=0; i<output.length; ++i) {
      const value = kernel.fieldValue(i);
      if (!Number.isFinite(value)) throw new Error("Non-finite field.");
      output[i] = value;
    }
    return output;
  } finally {
    kernel.closeBatch();
  }
}

async function receive({backend,module,start,rows}) {
  try {
    if (!engine) {
      if (!["js","wasm-gc","checked"].includes(backend)) throw new Error("Invalid backend.");
      const js = backend === "wasm-gc" ? undefined :
        await import("../_build/js/release/build/bulk/bulk.js");
      engine = backend === "js" ? js : (await WebAssembly.instantiate(module)).exports;
      if (backend === "checked") reference = js;
      port.postMessage({ready:true});
      return;
    }
    if (!Number.isSafeInteger(start) || start < 0 || !(rows instanceof Float64Array) ||
        !rows.length || rows.length % 4 || rows.length > 4096 * 4) {
      throw new Error("Malformed science chunk.");
    }
    const data = run(engine,start,rows);
    if (reference) {
      const expected = run(reference,start,rows);
      for (let i=0; i<data.length; ++i) {
        const a = data[i], b = expected[i];
        if (Math.abs(a-b) > 1e-12 * Math.max(1,Math.abs(a),Math.abs(b))) {
          throw new Error("Backend mismatch at row "+(start+Math.floor(i/7))+", column "+(i%7)+".");
        }
      }
    }
    port.postMessage({start,data},[data.buffer]);
  } catch (error) {
    port.postMessage({error:error.message || "Science calculation failed."});
  }
}

if (browser) port.onmessage = event => receive(event.data);
else port.on("message",receive);
