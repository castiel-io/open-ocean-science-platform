// Use the published worker and assets without an atlas, network or local Argo files.
import assert from 'node:assert/strict'
import { createHash } from 'node:crypto'
import { readFileSync } from 'node:fs'
import { basename, join } from 'node:path'
import { gzipSync, gunzipSync } from 'node:zlib'
import { here, scratch } from '../paths.mjs'
import { reliefFor } from '../modules/relief/tiles.mjs'

const hash = bytes => createHash('sha256').update(bytes).digest('hex')
const read = name => readFileSync(join(scratch, 'site', name))
const html = read('index.html').toString()
const key = html.match(/data-nearby="([0-9a-f]{64})"/)[1]
const manifest = read('nearby/' + key + '.json')
assert.equal(hash(manifest), key)
const { casts, date, revision } = JSON.parse(manifest)
const catalog = JSON.parse(read('nearby/index.json'))
const matches = JSON.parse(read('nearby/matches.json'))
assert.deepEqual([date, revision, casts.length, matches.length], [catalog.date, catalog.revision, 20, 20])
assert.deepEqual(casts.map(({ file, sha256 }) => ({ path: file, sha256 })),
  JSON.parse(readFileSync(join(here, 'data/nearby.json'))))

const worker = read(html.match(/data-url="\.\/(worker-[0-9a-f]{16}\.js)"/)[1])
const dispatch = new Function('self', 'fetch', worker + '\nreturn dispatch')({}, () => assert.fail('Unexpected fetch'))
const fileAt = () => dispatch({ action: 'fileAt', index: 0 })
const current = () => dispatch({ action: 'search', src: 'current', options: {} })
const stage = (entry, bytes) => dispatch({ action: 'nearby', entry, bytes })
await dispatch({ action: 'init' })
const original = await fileAt(), initial = await current()
let checked = 0, rejected = 0
for (const entry of casts) {
  const before = await fileAt()
  const bytes = read('nearby/' + entry.bundle + '.bin')
  const match = matches.find(m => m.file === entry.file)
  assert.ok(match && entry.public_sha256 !== entry.sha256)
  for (const [key, value] of Object.entries(match)) assert.equal(entry[key], value)
  const { data, input } = await stage(entry, bytes)
  assert.equal(await fileAt(), before)
  assert.equal(data.check.wasm, true)
  assert.equal(data.check.checked, entry.levels)
  assert.equal(data.profiles[0].rows.length, entry.levels)
  const p = data.profiles[0], grid = data.relief, ref = reliefFor(p)
  assert.equal(hash(Buffer.from(grid.z.buffer)), ref.sha256)
  assert.equal(Buffer.from(grid.area).toString('base64'), ref.area)
  assert.equal(grid.z.length, grid.w * grid.h)
  assert.ok(Math.abs(grid.z[grid.z.length >> 1] - Buffer.from(grid.area).readInt16LE(9408)) <= .501)
  checked += data.check.checked
  rejected += data.rejected.length
  await dispatch({ action: 'activate', input })
  const file = await fileAt()
  assert.equal(file.name, basename(entry.file))
  assert.equal(hash(await file.bytes()), entry.public_sha256)
  const [stats, row] = await current()
  assert.equal(stats.matched, 1)
  for (const k of ['file', 'wmo', 'cycle', 'direction', 'mode', 'observed', 'updated', 'lat', 'lon'])
    assert.equal(row[k], entry[k])
}
assert.deepEqual([checked, rejected], [6270, 18])

// A valid outer digest must not hide an inconsistent selection or computed row.
const active = await fileAt(), selected = await current()
const first = casts[0], bytes = read('nearby/' + first.bundle + '.bin')
await assert.rejects(stage(first, bytes.subarray(1)), /digest/)
await assert.rejects(stage({ ...first, public_sha256: first.sha256 }, bytes), /file/)
await assert.rejects(stage({ ...first, lat: 45 }, bytes), /profile/)
for (const patch of [{ lat: 45 }, { w: 2 }, { area: '' }, { sha256: '' }]) {
  const bad = JSON.parse(gunzipSync(bytes))
  Object.assign(bad.relief, patch)
  const altered = gzipSync(JSON.stringify(bad))
  await assert.rejects(stage({ ...first, bundle: hash(altered) }, altered), /relief/)
}
for (const change of [
  rows => rows.forEach(r => r.cycle++),
  rows => rows.find(r => r.kind === 'profile').juld++,
  rows => { rows.find(r => r.kind === 'profile').mode = 'R' },
  rows => { rows.find(r => r.kind === 'level').speed_m_s += 1 }
]) {
  const bad = JSON.parse(gunzipSync(bytes))
  change(bad.rows)
  const altered = gzipSync(JSON.stringify(bad))
  await assert.rejects(stage({ ...first, bundle: hash(altered) }, altered), /profile|物性/)
}
assert.equal(await fileAt(), active)
assert.deepEqual(await current(), selected)
await dispatch({ action: 'activate' })
assert.equal(await fileAt(), original)
assert.deepEqual(await current(), initial)
console.log('Nearby casts verified:', casts.length, 'files,', checked, 'levels,', rejected, 'rejected rows')
