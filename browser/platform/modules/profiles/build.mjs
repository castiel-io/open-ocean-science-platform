import {readFileSync, writeFileSync, mkdirSync, readdirSync, copyFileSync} from 'node:fs'
import {execFileSync} from 'node:child_process'
import {resolve, join, delimiter} from 'node:path'
import {fileURLToPath} from 'node:url'

const here = fileURLToPath(new URL('.', import.meta.url))
const root = resolve(process.env.TETHYS_ROOT || join(here, '../../../..'))
const scratch = join(root, '_build/platform/profiles')
const sdk = process.env.MOON_HOME && resolve(process.env.MOON_HOME)
const bin = sdk && join(sdk, 'bin')
const moon = process.env.MOON_BIN || (bin ? join(bin, process.platform === 'win32' ? 'moon.exe' : 'moon') : 'moon')
const read = path => readFileSync(path, 'utf8').replaceAll('\r\n', '\n')

// Compile a JS-only adapter in a separate module so the host library keeps
// supporting the other targets. Use the same source files as the CLI.
mkdirSync(join(scratch, 'adapter'), {recursive:true})
for (const name of ['moon.mod', 'LICENSE']) copyFileSync(join(root, name), join(scratch, name))
for (const dir of ['acoustics', 'profiles', 'column', 'seawater']) {
  mkdirSync(join(scratch, dir), {recursive:true})
  for (const file of readdirSync(join(root, dir))) {
    if (file === 'moon.pkg' || (file.endsWith('.mbt') && !file.endsWith('test.mbt'))) {
      copyFileSync(join(root, dir, file), join(scratch, dir, file))
    }
  }
}
copyFileSync(join(here, 'adapter.mbt'), join(scratch, 'adapter/adapter.mbt'))
copyFileSync(join(here, 'moon.pkg.in'), join(scratch, 'adapter/moon.pkg'))
execFileSync(moon, ['build', 'adapter', '--frozen', '--target', 'js', '--release', '-j', '3'], {
  cwd:scratch, stdio:'inherit',
  env:{...process.env, ...(sdk ? {MOON_HOME:sdk, PATH:bin+delimiter+process.env.PATH} : {}),
       TMP:scratch, TEMP:scratch, TMPDIR:scratch},
})
const compiled = read(join(scratch, '_build/js/release/build/adapter/adapter.js'))
const exports = compiled.match(/export\s*\{([^}]+)\};?\s*$/)
if (!exports) throw Error('Expected named exports in the adapter')
const names = exports[1].split(',').filter(s => s.trim()).map(s => {
  const [ref, key] = s.trim().split(/\s+as\s+/)
  return (key || ref) + ':' + ref
})

function station(id, name, date, water) {
  const table = read(join(root, 'docs', 'argo-'+id+'.csv')).trim().split(/\r?\n/).slice(1)
    .map(line => line.split(',').map(Number))
  const rows = table.map(([wmo, cycle, profile, level, lat, lon, p, t90, sp, s, t, rho, c, z]) =>
    ({level, z, t, s, rho, c, p, t90, sp}))
  const [, cycle, , , lat, lon] = table[0]
  return {id, name, date, lat, lon, cycle, water, rows}
}
const stations = [station('5900400','南太平洋','2003-09-27',4286), station('6902746','北大西洋','2017-07-08',5325)]
const prelude = '/* Tethys • castiel-io/tethys • Apache-2.0 • Argo GDAC */\n;(function(){\n"use strict";\nconst api=(()=>{\n'
const bundle = prelude + compiled.slice(0, exports.index) + '\nreturn {' + names.join(',') +
  '};\n})();\nconst profiles=' + JSON.stringify(stations) + ';\n' + read(join(here,'facade.js')) + '\n})();\n'
writeFileSync(join(here, 'bundle.js'), bundle)
console.log('ProfileEngine', Buffer.byteLength(bundle), 'bytes')
