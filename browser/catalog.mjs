import { openIndex, openGrid } from "../_build/js/release/build/browser/engine/engine.js";

export function filters(options) {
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
  return [names, values];
}

// Read only the first two bytes to choose the decoder, then process the
// entire stream. No filename or media type is required for an in-memory Blob.
export async function feed(index, open, drain, maxBytes = Infinity) {
  if (!(index instanceof Blob) || !index.size) throw new Error("Expected a local index File or Blob.");
  if (index.size > maxBytes) throw new RangeError("Catalog file too large.");
  let push, finish, decoded = 0;
  if (!open((write, end) => { push = write; finish = end; })) throw new Error("Invalid catalog query.");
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
      decoded += value.byteLength;
      if (decoded > maxBytes) {
        await reader.cancel().catch(() => {});
        throw new RangeError("Catalog file too large.");
      }
      if (!push(value)) {
        await reader.cancel();
        throw new Error("Malformed core profile index.");
      }
      if (drain) await drain();
    }
  } finally {
    reader.releaseLock();
  }
  if (!finish()) throw new Error("Incomplete or malformed core profile index.");
  if (drain) await drain();
}

export async function search({index, options = {}}) {
  const [names, values] = filters(options);
  const rows = [];
  await feed(index, ready => openIndex(names, values, ready, line => rows.push(JSON.parse(line))));
  return rows;
}

// Hold this object for repeat queries, or release it when changing datasets.
export async function buildGrid(index, maxBytes = Infinity) {
  let result;
  await feed(index, ready => openGrid(ready, (total, unlocated, cells, run) => {
    const counts = Object.freeze(Array.from(cells));
    result = Object.freeze({
      total, unlocated, counts,
      query(options = {}) {
        const rows = [];
        if (!run(...filters(options), line => rows.push(JSON.parse(line)))) {
          throw new Error("Invalid catalog query.");
        }
        return rows;
      }
    });
  }), undefined, maxBytes);
  return result;
}
