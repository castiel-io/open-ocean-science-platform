// Exercise the published entry point and its actual worker, without a network.
import { regions } from '../modules/relief/tiles.mjs'
import assert from 'node:assert/strict'
import { createHash } from 'node:crypto'
import { readFileSync, readdirSync } from 'node:fs'
import { join } from 'node:path'
import { scratch } from '../paths.mjs'
import { remote } from '../inputs.mjs'

const dir = join(scratch, 'site')
const read = name => readFileSync(join(dir, name))
const html = read('index.html').toString()
const names = ['index.html', 'LICENSE.txt']
assert.match(html, /href="\.\/LICENSE\.txt"/)
assert.doesNotMatch(html, /__EARTH__|\/\*WORKER\*\/|\/\*JS\*\//)
function asset(prefix, ext, attr) {
  const name = html.match(new RegExp(attr + '="\\./(' + prefix + '-[a-f0-9]{16}\\.' + ext + ')"'))?.[1]
  assert.ok(name, 'Missing site asset ' + prefix)
  names.push(name)
  const bytes = read(name)
  const hash = createHash('sha256').update(bytes).digest('hex').slice(0, 16)
  assert.equal(name, prefix + '-' + hash + '.' + ext)
  return bytes
}
const app = asset('app', 'js', 'src')
const earth = asset('earth', 'bin', 'data-url')
const worker = asset('worker', 'js', 'data-url')
assert.ok(html.includes(regions(({ sha256, z }) => {
  const file = 'region-' + sha256 + '.bin'
  names.push(file)
  assert.deepEqual(read(file), z)
  return sha256
})))
if (process.env.GITHUB_ACTIONS) assert.deepEqual(readdirSync(dir).sort(), names.sort())

const release = readFileSync(join(scratch, 'release', 'Tethys.html'), 'utf8')
for (const bytes of [app, worker, read('LICENSE.txt')]) {
  assert.ok(release.includes(bytes.toString().replace(/<\/script/gi, '<\\/script')))
}
assert.ok(release.includes(regions()))
assert.ok(release.includes(earth.toString('base64')))
assert.match(release, /id="worker" type="text\/plain" data-atlas="remote"/)
assert.doesNotMatch(release, /<script src=|data-nearby=|data-url=|href="\.\//)

const dispatch = new Function('self', 'fetch', worker + '\nreturn dispatch')({}, () => {
  throw Error('Unexpected network request on startup')
})
const data = await dispatch({action: 'init'})
assert.equal(data.check.checked, 3067)
assert.equal(data.check.wasm, true)
assert.equal(data.profiles.length, 31)
assert.equal(new Set(data.profiles.map(p => [p.lon, p.lat].join(','))).size, 29)
assert.equal(data.names.length, 30)
assert.equal(data.rejected.length, 1099)
// Use short synthetic fixtures here so this test can run offline.
const fixture = Object.fromEntries(Object.entries(remote).map(([key, entry]) => [
  key, { ...entry, sha256: createHash('sha256').update(key).digest('hex') }
]))
const load = new Function('self', 'fetch', 'caches', worker + '\nreturn remoteAtlas')({}, async (url, options) => {
  assert.equal(options.credentials, 'omit')
  if (url === remote.grid.url) return new Response('grid')
  if (url === remote.boundaries.url) return new Response('', { status: 503 })
  assert.equal(url, remote.boundaries.fallback)
  assert.equal(options.headers.Accept, 'application/vnd.github.raw+json')
  return new Response('boundaries')
}, undefined)
const tables = await load(fixture)
assert.equal(await tables.grid.text(), 'grid')
assert.equal(await tables.boundaries.text(), 'boundaries')
await assert.rejects(load({ ...fixture, boundaries: remote.boundaries }), /GSW-C/)
console.log('Site assets and offline demo verified:', data.backend, data.check.checked, 'levels')
