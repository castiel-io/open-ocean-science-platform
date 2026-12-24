import { createCache, cacheDirectorySize, openCacheIndex }
  from "../_build/js/release/build/browser/engine/engine.js";
import { feed, filters } from "./catalog.mjs";

// With a supplied WritableStream, close on success and abort on failure.
// Use a temporary destination until this resolves. Without a destination
// the caller receives a Blob that can be saved and reopened later.
export async function buildCache(index, destination) {
  const writer = destination === undefined ? null : destination.getWriter();
  const chunks = [];
  async function drain() {
    for (const chunk of chunks) await writer.write(chunk);
    chunks.length = 0;
  }
  try {
    await feed(index, ready => createCache(ready, chunk => chunks.push(chunk)),
      writer ? drain : undefined);
    if (writer) await writer.close();
    else return new Blob(chunks, {type: "application/octet-stream"});
  } catch (error) {
    if (writer) await writer.abort(error).catch(() => {});
    throw error;
  } finally {
    writer?.releaseLock();
  }
}

async function read(file, start, size) {
  return new Uint8Array(await file.slice(start, start + size).arrayBuffer());
}

// Only the trailer and directory are read here. Payloads are read and
// checked on demand. Keep the original index for rebuilding a damaged cache.
export async function openCache(file) {
  if (!(file instanceof Blob) || file.size < 16 || file.size > 2147483647) {
    throw new Error("Expected a local profile cache File or Blob.");
  }
  const trailer = await read(file, file.size - 16, 16);
  const size = cacheDirectorySize(trailer);
  const body = file.size - 16 - size;
  if (size < 0 || body < 0) throw new Error("Invalid profile cache trailer.");
  const directory = await read(file, body, size);
  let cache;
  const valid = openCacheIndex(trailer, directory, body, (total, blocks, plan) => {
    cache = Object.freeze({
      total, blocks,
      async query(options = {}) {
        let spans, push, finish;
        const rows = [];
        const ok = plan(...filters(options), (ranges, accept, end) => {
          spans = ranges;
          push = accept;
          finish = end;
        }, line => rows.push(JSON.parse(line)));
        if (!ok) throw new Error("Invalid catalog query.");
        for (let i = 0; i < spans.length; i += 2) {
          const data = await read(file, spans[i], spans[i + 1]);
          if (!push(data)) throw new Error("Invalid profile cache block.");
        }
        if (!finish()) throw new Error("Incomplete profile cache query.");
        return rows;
      }
    });
  });
  if (!valid) throw new Error("Invalid profile cache directory.");
  return cache;
}
