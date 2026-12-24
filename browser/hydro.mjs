import { readProfiles } from "./argo.mjs";
import { runHydro } from "../_build/js/release/build/browser/engine/engine.js";

export async function analyzeHydro({files, atlas, window = "", flow = ""}) {
  if (!atlas) throw new Error("Hydrography requires an atlas.");
  if (typeof window !== "string" || typeof flow !== "string") {
    throw new TypeError("Expected comma-separated window and flow settings.");
  }
  const {data, grid, boundaries} = await readProfiles(files, atlas);
  const rows = [];
  const error = runHydro(data, grid, boundaries, window, flow, line => rows.push(JSON.parse(line)));
  if (error) throw new Error(error);
  return rows;
}
