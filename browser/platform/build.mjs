import { regions } from './modules/relief/tiles.mjs'
import { readFileSync, writeFileSync, renameSync } from 'node:fs'
import { execFileSync } from 'node:child_process'
import { join } from 'node:path'
import { gunzipSync } from 'node:zlib'
import { createHash } from 'node:crypto'
import { here, root, compile } from './paths.mjs'
import { inputs, remote } from './inputs.mjs'

const read = p => readFileSync(join(here, p), 'utf8').replaceAll('\r\n', '\n')
const clean = s => s.replace(/<\/script/ig, '<\\/script')
const web = process.argv.includes('--web')
if (process.argv.slice(2).some(a => !['--download', '--web'].includes(a)))
  throw Error('Usage: node browser/platform/build.mjs [--web] [--download]')
const sources = await inputs(process.argv.includes('--download'))
const terrain = readFileSync(join(here, 'data/earth.gz'))
if (gunzipSync(terrain).length !== 4096 * 2048) throw Error('Unexpected ETOPO1 grid size')

compile('browser/engine', 'js')
compile('bulk', 'js')
compile('bulk', 'wasm-gc')
const modules = ['profiles', 'earthlab', 'oceanlab', 'relief', 'extra']
for (const id of [...modules.map(m => m + '/build'), 'extra/cast-build']) {
  execFileSync(process.execPath, [join(here, 'modules', id + '.mjs')], {
    cwd: here, stdio: 'inherit', env: {...process.env, TETHYS_ROOT: root}
  })
}

const { packWorker } = await import('./pack-worker.mjs')
const online = web ? await import('./web.mjs') : null
const workerCode = packWorker(web ? await online.webInputs(sources) : sources)
const engines = modules.map(n => read('modules/' + n + '/bundle.js'))
const views = ['terrain-tools/terrain-tools', 'series-view/series-view', 'extra/external', 'extra/cast-engine', 'extra/cast', 'extra/acoustic']
const scripts = ['geo-frame', 'geo-grid', 'region', 'shaders', 'renderer', 'science-scene', 'charts', 'desk', 'explore', 'motion', 'picking', 'nearby', 'combined', 'transect', 'path-water', 'path-view', 'ocean-path', 'regional-stats', 'regional', 'data-ui', 'experiment-data', 'experiment']
// Pin scientific resources independently of the UI, deployment and GPU backend.
const resources = createHash('sha256').update(JSON.stringify([
  JSON.parse(read('data/profiles.json')), remote.grid.sha256, remote.boundaries.sha256,
  read('data/tracks.txt'), JSON.parse(read('modules/relief/sites.json'))
])).update(terrain).digest('hex')
// Translate the initial shell before the larger computation bundle loads.
const messages = id => JSON.parse(read('src/' + id + '.en.json'))
const shell = messages('ui')
const features = Object.create(null)
for (const group of ['data', 'ocean', 'science', 'nearby', 'experiment', 'transect', 'ocean-path', 'regional']) {
  for (const [zh, en] of Object.entries(messages(group))) {
    if (Object.hasOwn(shell, zh) || Object.hasOwn(features, zh)) throw Error('Duplicate translation: ' + zh)
    features[zh] = en
  }
}
const locale = read('src/locale.js') + '\nLocale.start(' + JSON.stringify(shell) + ')'
new Function(locale)
const code = [
  'const pathRelief=' + JSON.stringify(JSON.parse(read('data/track-bed.json'))),
  'const experimentResources=' + JSON.stringify(resources),
  'Locale.add(' + JSON.stringify(features) + ')',
  ...engines, ...views.map(f => read('modules/' + f + '.js')),
  'const sample={rays:[],profile:ProfileEngine.profiles[0].rows.map(r=>[r.z,r.t])}',
  ...scripts.map(f => read('src/' + f + '.js')), 'startPage()'
].join('\n;\n')
const template = read('src/scene.html').replace('/*LOCALE*/', () => clean(locale)).replace('/*CSS*/', () => read('src/platform.css') + '\n' + read('src/transect.css') + '\n' + read('src/ocean-path.css') + '\n' + read('src/regional.css'))
new Function(workerCode)
new Function(code)
if (web) {
  online.buildWeb({ template, code, workerCode, terrain, sources })
} else {
  const html = template.replace('/*JS*/', () => clean(code))
    .replace('/*WORKER*/', () => clean(workerCode))
    .replace('__REGIONS__', () => regions())
    .replace('__EARTH__', () => terrain.toString('base64'))
  const output = join(here, 'Tethys.html')
  writeFileSync(output + '.tmp', html)
  renameSync(output + '.tmp', output)
  console.log('Tethys.html', Buffer.byteLength(html), 'bytes')
}
