// Stage only public runtime files. npm supplies the standard deterministic
// package/ tar prefix, normalized timestamps and npm-compatible metadata.
import { execFileSync } from 'node:child_process'
import { createHash } from 'node:crypto'
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { root, scratch } from '../platform/paths.mjs'
import metadata from './package.json' with { type: 'json' }

export const archive = join(scratch, 'tethys-' + metadata.version + '.tgz')
export const sha256 = data => createHash('sha256').update(data).digest('hex')

export function sources() {
  const files = new Map()
  function add(path, source = path) {
    const raw = readFileSync(join(root, source))
    if (path.endsWith('.wasm')) {
      const module = new WebAssembly.Module(raw)
      if (WebAssembly.Module.imports(module).length) throw Error('Unexpected Wasm imports')
      files.set(path, raw)
      return
    }
    const text = new TextDecoder('utf-8', { fatal: true }).decode(raw).replaceAll('\r\n', '\n')
    if (/sourceMappingURL|[a-z]:[\\/](?!\/)|\/(?:Users|home)\/|-----BEGIN .*PRIVATE KEY/i.test(text))
      throw Error('Review possible nonportable content in ' + path)
    files.set(path, Buffer.from(text))
  }
  for (const path of ['package.json', 'index.mjs', 'index.d.ts', 'bulk.d.ts', 'argo.d.ts', 'README.md', 'NOTICE']) add(path, 'browser/package/' + path)
  add('LICENSE')
  for (const name of ['argo', 'bulk', 'bulk-worker', 'cache', 'catalog', 'environment',
    'hydro', 'study', 'surface', 'worker', 'workflow']) add('browser/' + name + '.mjs')
  add('_build/js/release/build/browser/engine/engine.js')
  add('_build/js/release/build/bulk/bulk.js')
  add('_build/wasm-gc/release/build/bulk/bulk.wasm')
  return files
}

export function temporary(prefix) {
  const base = process.env.TETHYS_PACKAGE_TMP || scratch
  mkdirSync(base, { recursive: true })
  return mkdtempSync(join(base, prefix))
}

export function pack(files) {
  const stage = temporary('tethys-pack-')
  try {
    for (const [path, data] of files) {
      const file = join(stage, path)
      mkdirSync(dirname(file), { recursive: true })
      writeFileSync(file, data, { mode: 0o644 })
    }
    const args = ['pack', '--ignore-scripts', '--offline', '--json', '--no-audit', '--no-fund']
    // npm.cmd is a batch file on Windows. Pass only fixed arguments to cmd.
    const [program, ...argv] = process.platform === 'win32'
      ? ['cmd.exe', '/d', '/c', 'npm.cmd', ...args] : ['npm', ...args]
    const result = execFileSync(program, argv, { cwd: stage, encoding: 'utf8' })
    const [info] = JSON.parse(result)
    if (info.name !== metadata.name || info.version !== metadata.version ||
        info.files.length !== files.size || info.files.some(f => !files.has(f.path)))
      throw Error('Unexpected npm package contents')
    return readFileSync(join(stage, info.filename))
  } finally {
    rmSync(stage, { recursive: true, force: true })
  }
}

if (import.meta.main) {
  const data = pack(sources())
  mkdirSync(scratch, { recursive: true })
  writeFileSync(archive, data)
  console.log(metadata.name, metadata.version, data.length, 'bytes', sha256(data))
}
