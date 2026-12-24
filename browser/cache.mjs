import { createCache, cacheDirectorySize, openCacheIndex, startCacheEdit }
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
      update: changes => revise(file, trailer, directory, body, changes),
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

// Persist just the small patch alongside the base file. Its directory
// fingerprint detects a mismatched snapshot, not the identity of the author.
async function digest(bytes) {
  if (!globalThis.crypto?.subtle) throw new Error("Cache updates need a secure context.");
  const hash = await globalThis.crypto.subtle.digest("SHA-256", bytes);
  return Array.from(new Uint8Array(hash), x => x.toString(16).padStart(2, "0")).join("");
}

function actions(changes) {
  if (!changes || ![Object.prototype, null].includes(Object.getPrototypeOf(changes)) ||
      Object.keys(changes).some(k => k !== "upsert" && k !== "remove")) {
    throw new TypeError("Expected upsert and remove lists or a saved patch.");
  }
  const {upsert = [], remove = []} = changes;
  if (!Array.isArray(upsert) || !Array.isArray(remove) ||
      upsert.length + remove.length > 4096 || !upsert.length && !remove.length) {
    throw new Error("Expected 1 to 4096 changes.");
  }
  const lists = [Array.from(upsert), Array.from(remove)];
  let remaining = 4 * 1024 * 1024;
  for (const list of lists) {
    for (const text of list) {
      if (typeof text !== "string" || !text.length || text.length > 4096 ||
          text.length > remaining || /[^ -~]/.test(text)) {
        throw new Error("Expected single-line ASCII changes, at most 4 MiB in total.");
      }
      remaining -= text.length;
    }
  }
  return lists;
}

async function revise(file, trailer, directory, body, changes) {
  let lists, expected, checksum;
  if (changes instanceof Blob) {
    if (!changes.size || changes.size > 9 * 1024 * 1024) throw new Error("Invalid patch size.");
    const doc = JSON.parse(new TextDecoder("utf-8", {fatal: true}).decode(await changes.arrayBuffer()));
    if (!Array.isArray(doc) || doc.length !== 5 || doc[0] !== "ARGOpatch1" ||
        typeof doc[1] !== "string" || typeof doc[4] !== "string" ||
        doc[1].length !== 64 || doc[4].length !== 64) throw new Error("Invalid cache patch.");
    expected = doc[1];
    checksum = doc[4];
    lists = actions({upsert: doc[2], remove: doc[3]});
  } else {
    lists = actions(changes);
  }
  const base = await digest(directory);
  if (expected !== undefined && expected !== base) throw new Error("Wrong base cache for patch.");
  const bodyParts = ["ARGOpatch1", base, ...lists];
  const stamp = await digest(new TextEncoder().encode(JSON.stringify(bodyParts)));
  if (checksum !== undefined && checksum !== stamp) throw new Error("Damaged cache patch.");
  let spans, push, finish, stats;
  const parts = [];
  let cursor = 0;
  const valid = startCacheEdit(trailer, directory, body, ...lists,
    (ranges, accept, end) => { spans = ranges; push = accept; finish = end; },
    (offset, size, replacement) => {
      if (cursor < offset) parts.push(file.slice(cursor, offset));
      if (replacement.length) parts.push(replacement);
      cursor = offset + size;
    },
    (scanned, inserted, replaced, removed, unchanged) => {
      stats = {scanned, inserted, replaced, removed, unchanged};
    });
  if (!valid) throw new Error("Invalid or duplicate change path or row.");
  for (let i = 0; i < spans.length; i += 2) {
    if (!push(await read(file, spans[i], spans[i + 1]))) {
      throw new Error("Damaged block, ambiguous path or non-newer revision.");
    }
  }
  if (!finish() || cursor !== file.size) throw new Error("Unknown removal or update too large.");
  const patch = new Blob([JSON.stringify([...bodyParts, stamp])], {type: "application/json"});
  return {file: new Blob(parts, {type: "application/octet-stream"}), patch, ...stats};
}
