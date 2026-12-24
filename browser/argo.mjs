import { runBatch, openProfileAtlas, gridHash, boundariesHash }
  from "../_build/js/release/build/browser/engine/engine.js";

const MiB = 1024 * 1024;

function size(input, limit = 16 * MiB) {
  const n = input instanceof Blob ? input.size :
    input instanceof ArrayBuffer || input instanceof Uint8Array ? input.byteLength : 0;
  if (!n || n > limit) {
    throw new Error(`Expected a nonempty File, Blob, ArrayBuffer or Uint8Array up to ${limit} bytes.`);
  }
  return n;
}

export async function bytes(input, limit = 16 * MiB) {
  size(input, limit);
  if (input instanceof Blob) return new Uint8Array(await input.arrayBuffer());
  return new Uint8Array(input);
}

async function header(input, expected) {
  if (!globalThis.crypto?.subtle) throw new Error("Atlas verification needs a secure context.");
  const text = new TextDecoder("utf-8", {fatal: true, ignoreBOM: true})
    .decode(await bytes(input));
  const normalized = text.replace(/\r\n/g, "\n");
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(normalized));
  const hex = Array.from(new Uint8Array(digest), b => b.toString(16).padStart(2, "0")).join("");
  if (hex !== expected) throw new Error("Unexpected GSW-C header. Check the version and file order.");
  return normalized;
}

function verifyAtlas(atlas) {
  return Promise.all([
    header(atlas?.grid, gridHash()), header(atlas?.boundaries, boundariesHash())
  ]);
}

export async function readProfiles(files, atlas) {
  if (!Array.isArray(files) || files.length < 1 || files.length > 32) {
    throw new Error("Expected 1 to 32 local Argo files.");
  }
  const inputs = files.slice();
  if (inputs.reduce((n, input) => n + size(input), 0) > 64 * MiB) {
    throw new Error("Argo files exceed the 64 MiB browser batch limit.");
  }
  const [grid, boundaries] = atlas === undefined ? ["", ""] : await verifyAtlas(atlas);
  const data = await Promise.all(inputs.map(file => bytes(file)));
  return { data, grid, boundaries };
}

// A batch stays local. Resolve only after all inputs and every result have
// been validated. Use the module worker to keep computation off the UI thread.
export async function analyze(options) {
  return analyzeBatch(options);
}

// Keep the verified input strings out of the long-lived closure. Closing the
// session releases its reference. An analysis already started can still finish.
function session(run) {
  return Object.freeze({
    async analyze(options) {
      if (!run) throw new Error("The atlas session is closed.");
      return analyzeBatch(options, run);
    },
    close() { run = undefined; }
  });
}

export async function openAtlas(atlas) {
  const [grid, boundaries] = await verifyAtlas(atlas);
  let result;
  if (!openProfileAtlas(grid, boundaries, run => { result = session(run); })) {
    throw new Error("Could not read the salinity atlas.");
  }
  return result;
}

async function analyzeBatch(
  {files, atlas, levels = false, compare = false, depths, science = false, bearing}, run
) {
  if (run && atlas !== undefined) throw new Error("A session already has an atlas.");
  const hasAtlas = Boolean(run || atlas);
  if (typeof levels !== "boolean" || typeof compare !== "boolean") {
    throw new TypeError("levels and compare must be booleans.");
  }
  if (depths !== undefined && (!Array.isArray(depths) || !depths.length ||
      depths.length > 64 || !Array.from(depths).every(z => Number.isFinite(z) && z >= 0))) {
    throw new Error("Expected 1 to 64 finite nonnegative depths in metres.");
  }
  if (!hasAtlas && (compare || depths)) throw new Error("Comparison requires an atlas.");
  if (bearing !== undefined) {
    if (!Number.isFinite(bearing) || bearing < 0 || bearing > 360) {
      throw new TypeError("Expected bearing in degrees from 0 to 360.");
    }
    if (!hasAtlas) throw new Error("Geocentric output requires an atlas.");
  }
  let path = "";
  if (science !== false) {
    if (!hasAtlas) throw new Error("Science output requires an atlas.");
    if (science === true) {
      path = "10,1000,2";
    } else {
      const values = [science?.topM, science?.bottomM, science?.angleDeg];
      if (!values.every(Number.isFinite)) throw new Error("Expected topM, bottomM and angleDeg.");
      path = values.join(",");
    }
  }
  const targets = depths?.join(",") ?? "";
  const { data, grid, boundaries } = await readProfiles(files, atlas);
  const rows = [];
  const args = [levels, compare, targets, path, String(bearing ?? ""), line => rows.push(JSON.parse(line))];
  const error = run ? run(data, ...args) : runBatch(data, grid, boundaries, ...args);
  if (error) throw new Error(error);
  return rows;
}
