import { filters, search } from "./catalog.mjs";
import { openCache } from "./cache.mjs";
import { readProfiles } from "./argo.mjs";
import { runStudy, gridHash, boundariesHash } from "../_build/js/release/build/browser/engine/engine.js";

const limit = 4096;

// Catalog dates have second precision and positions are rounded to 0.001 degrees.
export function matchesStation(entry, profile) {
  if (!(profile?.kind === "profile" && profile.profile === 0 &&
      entry.wmo === profile.wmo && entry.cycle === profile.cycle &&
      entry.direction === profile.direction && entry.mode === profile.mode &&
      entry.mode === "D" && /^\d{14}$/.test(entry.observed) &&
      [entry.lon, entry.lat, profile.lat, profile.lon, profile.juld].every(Number.isFinite))) return false;
  const s = entry.observed;
  if (+s.slice(0,4) < 100) return false; // Date.UTC maps two-digit years to 1900–1999.
  const observed = Date.UTC(+s.slice(0,4), +s.slice(4,6)-1, +s.slice(6,8),
    +s.slice(8,10), +s.slice(10,12), +s.slice(12));
  const diff = Math.abs(entry.lon - profile.lon);
  return diff <= 360 && Math.min(diff, 360 - diff) <= 0.000500001 &&
    Math.abs(entry.lat - profile.lat) <= 0.000500001 &&
    Math.abs(Date.UTC(1950,0,1) + 86400000 * profile.juld - observed) <= 1000.002;
}

async function fingerprint(data) {
  const hash = await crypto.subtle.digest("SHA-256", data);
  return Array.from(new Uint8Array(hash), b => b.toString(16).padStart(2,"0")).join("");
}

// Explicit source order determines the transect. Never infer file identity
// from a local filename or from the order of the catalog search results.
export async function study({index, cacheFile, options = {}, sources, atlas, section,
    science = {topM:10, bottomM:1000, angleDeg:2}, bearing, levels = true}) {
  if ((index === undefined) === (cacheFile === undefined)) throw new Error("Provide one index or cacheFile.");
  const [names, values] = filters(options);
  if (names.includes("limit") || names.includes("track")) throw new Error("Study queries cannot use limit or track.");
  const query = Object.fromEntries(names.map((k, i) => [k, values[i]]));
  if (!Array.isArray(sources) || sources.length < 2 || sources.length > 32) {
    throw new Error("Expected 2 to 32 ordered sources.");
  }
  const paths = Array.from(sources, s => s?.path);
  const files = Array.from(sources, s => s?.file);
  if (new Set(paths).size !== paths.length || paths.some(p => typeof p !== "string" || !p)) {
    throw new Error("Expected distinct catalog paths.");
  }
  const ray = [science?.topM, science?.bottomM, science?.angleDeg];
  if (!atlas || !ray.every(Number.isFinite) || !Number.isFinite(bearing) ||
      typeof levels !== "boolean" || !Array.isArray(section) || !section.length ||
      section.length > 64 || !Array.from(section).every(Number.isFinite)) {
    throw new Error("Expected atlas, section depths, ray settings, bearing and a boolean levels flag.");
  }
  const depths = Array.from(section);
  const inputs = {grid: atlas.grid, boundaries: atlas.boundaries};
  const [summary, ...hits] = index !== undefined ?
    await search({index, options:{...query, limit}}) :
    await (await openCache(cacheFile)).query({...query, limit});
  if (summary.matched !== hits.length) throw new Error("Narrow the query to at most 4096 results.");
  const selected = paths.map(path => {
    const found = hits.filter(row => row.file === path);
    if (found.length !== 1) throw new Error("Each source must match exactly one query result.");
    return found[0];
  });
  const {data: bytes, grid, boundaries} = await readProfiles(files, inputs);
  // A caller can mutate an ArrayBuffer while asynchronous hashing is in progress.
  const data = bytes.map((b, i) => files[i] instanceof ArrayBuffer ? b.slice() : b);
  const rows = [];
  const error = runStudy(data, grid, boundaries, depths.join(","), ray.join(","),
    String(bearing), levels, line => rows.push(JSON.parse(line)));
  if (error) throw new Error(error);
  const primary = rows.filter(row => row.kind === "profile" && row.profile === 0);
  if (primary.length !== paths.length || selected.some((e, i) => !matchesStation(e, primary[i]))) {
    throw new Error("Primary profile and catalog identity, time or position disagree.");
  }
  const stations = [];
  for (const [i, entry] of selected.entries()) {
    stations.push({station:i, entry, sha256:await fingerprint(data[i])});
  }
  return [{kind:"study", query, matched:summary.matched, stations, depths_m:depths,
    top_m:ray[0], bottom_m:ray[1], angle_deg:ray[2], bearing_deg:bearing, levels,
    grid_sha256:gridHash(), boundaries_sha256:boundariesHash()}, ...rows];
}
