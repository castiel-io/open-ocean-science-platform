import { execFileSync } from "node:child_process";
import { copyFileSync, mkdirSync, readFileSync, readdirSync, writeFileSync } from "node:fs";
import { delimiter, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

export const root = resolve(process.env.TETHYS_ROOT || fileURLToPath(new URL("../../../", import.meta.url)));
export const read = file => readFileSync(file, "utf8").replaceAll("\r\n", "\n");

// Isolate the two lab adapters so they can call internal functions without
// adding experimental entry points to the scientific packages.
export function compileLab(name, packages, sources) {
  const work = resolve(process.env.TETHYS_LAB_BUILD || join(root, "_build/platform"), name);
  const adapter = join(work, "lab");
  mkdirSync(adapter, { recursive: true });
  for (const file of ["moon.mod", "LICENSE"]) copyFileSync(join(root, file), join(work, file));

  const seen = new Set();
  function include(pkg) {
    if (seen.has(pkg)) return;
    seen.add(pkg);
    const src = join(root, pkg);
    const dir = join(work, pkg);
    mkdirSync(dir, { recursive: true });
    for (const file of readdirSync(src)) {
      if (file === "moon.pkg" || (file.endsWith(".mbt") && !file.endsWith("test.mbt"))) {
        copyFileSync(join(src, file), join(dir, file));
      }
    }
    const manifest = read(join(src, "moon.pkg"));
    for (const [, dep] of manifest.matchAll(/"castiel-io\/tethys\/(\w+)"/g)) include(dep);
  }
  for (const dep of packages) if (!dep.includes("/")) include(dep);
  const imports = packages.map(dep => dep.includes("/") ? dep : "castiel-io/tethys/" + dep);
  writeFileSync(join(adapter, "moon.pkg"), [
    "import {",
    ...imports.map(s => "  " + JSON.stringify(s) + ","),
    "}",
    'pkgtype(kind: "foreign_library")',
    'supported_targets = "+js"',
    'options(link: { "js": { "format": "esm" } })',
    "",
  ].join("\n"));
  for (const [path, source] of Object.entries(sources)) writeFileSync(join(work, path), source);

  const home = process.env.MOON_HOME;
  const bin = home && join(home, "bin");
  const exe = process.platform === "win32" ? "moon.exe" : "moon";
  const moon = process.env.MOON_BIN || (bin ? join(bin, exe) : exe);
  const env = { ...process.env, TEMP: work, TMP: work, TMPDIR: work };
  if (bin) env.PATH = bin + delimiter + (env.PATH || "");
  execFileSync(moon, ["build", "lab", "--target", "js", "--release", "--frozen", "-j", "2"], {
    cwd: work, env, stdio: "inherit", windowsHide: true,
  });

  const esm = read(join(work, "_build/js/release/build/lab/lab.js"));
  const out = esm.match(/export\s*\{([^{}]+)\};?\s*$/);
  if (!out || /^\s*import\s/m.test(esm)) throw Error("Expected a self-contained MoonBit JS module");
  const bindings = out[1].split(",").map(s => s.trim()).filter(Boolean).map(pair => {
    const [fn, key = fn] = pair.split(/\s+as\s+/);
    return key + ":" + fn;
  });
  return "(function(){\n" + esm.slice(0, out.index) + "\nreturn {" + bindings.join(",") + "};\n})()";
}

export function saveLab(url, code) {
  if (/<\/script|sourceMappingURL/i.test(code)) throw Error("Unsafe inline script");
  new Function(code);
  writeFileSync(new URL("./bundle.js", url), code);
  console.log(fileURLToPath(new URL(".", url)).split(/[\\/]/).at(-2), Buffer.byteLength(code), "bytes");
}
