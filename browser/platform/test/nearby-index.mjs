// Run with no arguments for fixtures, or pass the original .gz and site root.
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { join } from 'node:path'
import { createHash } from 'node:crypto'
import { gzipSync } from 'node:zlib'
import { buildNearby } from '../nearby-index.mjs'
import { buildGrid } from '../../catalog.mjs'

function worker(read, fetch) {
  const messages = []
  const self = { postMessage: result => messages.push(result) }
  new Function('self', 'fetch', read('worker.js').toString())(self, fetch || (path => new Response(read(path))))
  return async data => {
    const n = messages.length
    await self.onmessage({ data })
    return messages.slice(n).find(m => m.id === data.id)
  }
}

const source = rows => gzipSync([
  '# Date of update : 20240501234500',
  'file,date,latitude,longitude,ocean,profiler_type,institution,date_update',
  ...rows.map(row => 'aoml/12345/profiles/' + row + ',P,800,XX,20240501234400')
].join('\n'))
const files = new Map()
const emit = (key, value) => files.set(key, value)
const read = key => files.get(key)
const line = 'R12345_001D.nc,20240401000000,0,-180'
const base = source([
  line, 'D12345_002.nc,20240402000000,0,180', 'D12345_003.nc,20240402000000,0,-180',
  'R12345_004.nc,,0,180', 'D12345_005.nc,20240402000000,0,179.999999',
  'D12345_006.nc,20240402000000,90,199.99', 'D12345_007.nc,20240402000000,90,10',
  'D12345_008.nc,20240402000000,,', 'D12345_009.nc,20240402000000,0,0'
])
await buildNearby(base, emit, [{ path: 'aoml/12345/profiles/R12345_001D.nc' }])
const [choice] = JSON.parse(read('matches.json'))
assert.deepEqual([choice.direction, choice.ocean, choice.profiler_type, choice.institution], ['D', 'P', '800', 'XX'])
assert.equal(JSON.parse(read('index.json')).unlocated, 1)
const centre = { id: 1, lon: 180, lat: 0, radiusKm: 0 }
const calls = []
const run = worker(read, path => { calls.push(path); return new Response(read(path)) })
const hits = await run(centre)
assert.deepEqual(hits.rows.map(r => r.cycle), [2, 3, 1, 4])
assert.equal(hits.rows[2].direction, 'D')
assert.equal(hits.rows[3].observed, null)
const requests = calls.length
assert.deepEqual(await run({ ...centre, lon: -180 }), hits)
assert.equal(calls.length, requests)
assert.equal((await run({ ...centre, radiusKm: 0.1, limit: 0 })).matched, 5)
assert.equal((await run({ ...centre, lat: 90 })).matched, 2)
assert.equal((await run({ ...centre, lat: -90 })).matched, 0)
assert.equal((await run({ ...centre, lon: NaN })).error, 'index')
assert.equal((await run({ ...centre, limit: -1 })).error, 'index')
await assert.rejects(buildNearby(source([line, line]), () => {}), /Duplicate/)
await assert.rejects(buildNearby(source([line.replace('20240401', '20240431')]), () => {}))
await assert.rejects(buildNearby(source([line.replace('12345', '12346')]), () => {}))

for (const bad of [new Response('invalid'), new Response(null, { status: 404 })]) {
  let failed = false
  const recover = worker(read, path => {
    if (!failed && path.endsWith('.bin')) {
      failed = true
      return bad
    }
    return new Response(read(path))
  })
  const partial = await recover(centre)
  assert.equal(partial.complete, false)
  assert.equal(partial.missing, 1)
  assert.deepEqual(await recover(centre), hits)
}
const delayed = worker(read, (path, { signal }) => {
  if (path === 'index.json' && !signal.aborted) {
    return new Promise((resolve, reject) => signal.addEventListener('abort', () => reject(signal.reason)))
  }
  throw Error('Unexpected fetch')
})
const pending = delayed(centre)
await delayed({ cancel: true })
assert.equal(await pending, undefined)
// An older network response can still resolve after a signal is aborted.
let finish
const late = worker(read, path => {
  if (finish) return new Response(read(path))
  return new Promise(resolve => { finish = () => resolve(new Response(read(path))) })
})
const stale = late(centre)
assert.equal((await late({ ...centre, id: 2, lon: 0 })).rows[0].cycle, 9)
finish()
assert.equal(await stale, undefined)
console.log('Nearby fixtures passed')

const [file, root] = process.argv.slice(2)
if (file || root) {
  const bytes = readFileSync(file)
  const grid = await buildGrid(new Blob([bytes]))
  const readSite = key => readFileSync(join(root, 'nearby', key))
  const manifest = JSON.parse(readSite('index.json'))
  const sha = data => createHash('sha256').update(data).digest('hex')
  assert.equal(manifest.revision, sha(bytes))
  assert.equal(manifest.total, grid.total)
  assert.equal(manifest.unlocated, grid.unlocated)
  for (const [id, count, digest] of manifest.tiles) {
    assert.equal(count, grid.counts[id])
    assert.equal(sha(readSite(id + '-' + digest.slice(0, 16) + '.bin')), digest)
  }
  const query = worker(readSite)
  const samples = [[142.518, 11.304], [124.31, 35.539], [-133.408, -32.436],
    [180, 0], [142.6, 11.2, 0.1], [-180, 0], [41, 90], [30, -90], [-174.999, 65, 250]]
  for (let i = 1; i <= 30; i++) samples.push([i * 89 % 360 - 180, i * 47 % 180 - 90, i * 10])
  for (const [lon, lat, radiusKm = 100] of samples) {
    const near = [lon, lat, radiusKm].join(',')
    const [summary, ...all] = grid.query({ near, limit: 100000 })
    assert.equal(summary.matched, all.length)
    all.sort((a, b) => a.distance_km - b.distance_km || Number(b.observed) - Number(a.observed) ||
      (a.file < b.file ? -1 : 1))
    for (const limit of [1, 10, 100]) {
      const result = await query({ id: 1, lon, lat, radiusKm, limit })
      assert.equal(result.complete, true)
      assert.equal(result.matched, all.length)
      assert.equal(result.rows.length, Math.min(limit, all.length))
      result.rows.forEach((r, i) => {
        assert.ok(Math.abs(r.distance_km - all[i].distance_km) < 1e-8, near)
        for (const key of ['file', 'wmo', 'cycle', 'mode', 'direction', 'observed', 'lat', 'lon']) {
          assert.equal(r[key], all[i][key], near)
        }
      })
    }
  }
  console.log('Nearby snapshot verified:', manifest.date, manifest.tiles.length, 'tiles,', samples.length, 'locations')
}
