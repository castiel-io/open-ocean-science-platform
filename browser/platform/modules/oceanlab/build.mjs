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

// Keep the boundary/null encoding identical to cmd/bgc.
const report = read(join(root, "cmd/bgc/main.mbt"));
const end = report.indexOf("fn read_cast(");
if (end < 0 || !report.includes("fn segment(")) throw Error("Unexpected BGC command layout");
sources["lab/oxygen_report.mbt"] = report.slice(0, end);
sources["lab/par_report.mbt"] = read(join(root, "cmd/par/report.mbt"));
const radiometry = JSON.parse(local("../../data/par.json"));
const measured = JSON.parse(local("../../data/oxygen.json"));
measured.second = JSON.parse(local("../../data/oxygen-cycle.json"));
measured.chla = JSON.parse(local("../../data/oxygen-chla.json"));
const kernels = compileLab("oceanlab", [
  "hydro", "modes", "currents", "drift", "coastal", "estuary",
  "carbonate", "oxygen", "seawater", "optics", "moonbitlang/core/math",
], sources);

saveLab(import.meta.url, [
  ";(function(){", '"use strict";',
  "const kernels=" + kernels + ";",
  "const oxygenCasts=" + JSON.stringify(measured) + ";", local("oxygen.js"),
  "const parCasts=" + JSON.stringify(radiometry) + ";", local("par.js"),
  local("observations.js"), local("local-data.js"), local("labs.js"), "})();\n",
].join("\n"));
