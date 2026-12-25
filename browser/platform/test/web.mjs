// Exercise the published entry point and its actual worker, without a network.
import assert from 'node:assert/strict'
import { createHash } from 'node:crypto'
import { readFileSync, readdirSync } from 'node:fs'
import { join } from 'node:path'
import { scratch } from '../paths.mjs'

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
if (process.env.GITHUB_ACTIONS) assert.deepEqual(readdirSync(dir).sort(), names.sort())

const release = readFileSync(join(scratch, 'release', 'Tethys.html'), 'utf8')
for (const bytes of [app, worker, read('LICENSE.txt')]) {
  assert.ok(release.includes(bytes.toString().replace(/<\/script/gi, '<\\/script')))
}
assert.ok(release.includes(earth.toString('base64')))
assert.match(release, /id="worker" type="text\/plain" data-atlas="remote"/)
assert.doesNotMatch(release, /<script src=|data-url=|href="\.\//)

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
console.log('Site assets and offline demo verified:', data.backend, data.check.checked, 'levels')
