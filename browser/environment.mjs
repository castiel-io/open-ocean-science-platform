import { runSeries, runTerrain } from "../_build/js/release/build/browser/engine/engine.js";
import { bytes } from "./argo.mjs";

// Input order matches the command line. No URLs, automatic downloads or
// implicit unit conversions. Validate the whole batch before returning rows.
export async function analyzeSeries({series, files, detail = false}) {
  if (!["waves", "wave-events", "wave-spectrum", "wind-power", "wave-power", "tides", "enso", "heat", "marine-heatwaves", "marine-extremes", "sst-trend", "constituents", "tide-selection", "backtest"].includes(series) || typeof detail !== "boolean") {
    throw new TypeError("Expected waves, wave-events, wave-spectrum, wind-power, wave-power, tides, backtest, constituents, tide-selection, enso, heat, marine-heatwaves, marine-extremes or sst-trend and a boolean detail flag.");
  }
  if (!Array.isArray(files) || (series === "backtest" ? files.length < 1 || files.length > 8
      : files.length !== (["waves", "wave-events", "wave-spectrum", "wind-power", "wave-power", "constituents", "tide-selection"].includes(series) ? 1 : 2))) throw new Error("Wrong series file count.");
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
