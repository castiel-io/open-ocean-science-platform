import { openIndex } from "../_build/js/release/build/browser/engine/engine.js";

// Read only the first two bytes to choose the decoder, then process the
// entire stream. No filename or media type is required for an in-memory Blob.
export async function search({ index, options = {} }) {
  if (!(index instanceof Blob) || !index.size) throw new Error("Expected a local index File or Blob.");
  if (!options || typeof options !== "object" || Array.isArray(options) ||
      ![Object.prototype, null].includes(Object.getPrototypeOf(options))) {
    throw new TypeError("Expected query options.");
  }
  const names = Object.keys(options);
  const values = names.map(key => {
    const value = options[key];
    if (typeof value === "string" || Number.isSafeInteger(value)) return String(value);
    throw new TypeError("Expected a string or integer filter.");
  });
  const rows = [];
  let push, finish;
  const valid = openIndex(names, values, (feed, end) => {
    push = feed;
    finish = end;
  }, line => rows.push(JSON.parse(line)));
  if (!valid) throw new Error("Invalid catalog query.");
  const magic = new Uint8Array(await index.slice(0, 2).arrayBuffer());
  let stream = index.stream();
  if (magic[0] === 31 && magic[1] === 139) {
    stream = stream.pipeThrough(new DecompressionStream("gzip"));
  }
  const reader = stream.getReader();
  try {
    for (;;) {
      const {value, done} = await reader.read();
      if (done) break;
      if (!push(value)) {
        await reader.cancel();
        throw new Error("Malformed core profile index.");
      }
    }
  } finally {
    reader.releaseLock();
  }
  if (!finish()) throw new Error("Incomplete or malformed core profile index.");
  return rows;
}
