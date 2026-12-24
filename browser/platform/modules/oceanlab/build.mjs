import { join } from "node:path";
import { compileLab, read, root, saveLab } from "../compile-labs.mjs";

const local = path => read(new URL(path, import.meta.url));
const sources = { "hydro/oceanlab_bridge.mbt": local("hydro_bridge.mbt") };
for (const file of ["coast", "dynamics", "ecology", "files", "observations", "section"]) {
  const path = "lab/" + file + ".mbt";
  sources[path] = local(path);
}

// Use the same reporting functions as the CLI for imported current grids.
const drift = read(join(root, "cmd/drift/main.mbt"));
const stop = drift.indexOf("fn run()");
if (stop < 0 || !drift.includes("fn report_plastic(")) throw Error("Unexpected drift command layout");
sources["lab/drift_reports.mbt"] = drift.slice(0, stop).replaceAll("@model.", "@drift.");

const kernels = compileLab("oceanlab", [
  "hydro", "modes", "currents", "drift", "coastal", "estuary",
  "carbonate", "oxygen", "optics", "moonbitlang/core/math",
], sources);

saveLab(import.meta.url, [
  ";(function(){", '"use strict";',
  "const kernels=" + kernels + ";",
  local("observations.js"), local("local-data.js"), local("labs.js"), "})();\n",
].join("\n"));
