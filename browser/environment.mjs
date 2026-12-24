import { runSeries, runTerrain } from "../_build/js/release/build/browser/engine/engine.js";
import { bytes } from "./argo.mjs";

// Input order matches the command line. No URLs, automatic downloads or
// implicit unit conversions. Validate the whole batch before returning rows.
export async function analyzeSeries({series, files, detail = false}) {
  if (!["waves", "tides", "enso", "heat"].includes(series) || typeof detail !== "boolean") {
    throw new TypeError("Expected waves, tides, enso or heat and a boolean detail flag.");
  }
  const count = series === "waves" ? 1 : 2;
  if (!Array.isArray(files) || files.length !== count) throw new Error("Wrong series file count.");
  const inputs = await Promise.all(Array.from(files, file => bytes(file, 8 * 1024 * 1024)));
  const rows = [];
  const error = runSeries(series, inputs, detail, line => rows.push(JSON.parse(line)));
  if (error) throw new Error(error);
  return rows;
}

export async function checkTerrain({file, coast, etopo}) {
  const [cdf, shape, samples] = await Promise.all([
    bytes(file),
    coast === undefined ? new Uint8Array() : bytes(coast),
    etopo === undefined ? new Uint8Array() : bytes(etopo, 65536)
  ]);
  const rows = [];
  const error = runTerrain(cdf, shape, samples, line => rows.push(JSON.parse(line)));
  if (error) throw new Error(error);
  return rows;
}
