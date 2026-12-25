// Convert a validated GDAC core directory to independently verifiable 5° tiles.
// Only the locator, observation timestamp and position go into the search data.
import assert from 'node:assert/strict'
import { createHash } from 'node:crypto'
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import { gzipSync, createGunzip } from 'node:zlib'
import { createInterface } from 'node:readline'
import { Readable } from 'node:stream'
import { buildGrid } from '../catalog.mjs'

const hash = data => createHash('sha256').update(data).digest('hex')
const readJSON = file => JSON.parse(readFileSync(file, 'utf8'))

export async function buildNearby(input, emit, wanted = [], global = false) {
  // Retain the three additional GDAC columns only for curated casts. The
  // search engine intentionally omits these codes from ordinary query results.
  const paths = new Set(wanted.map(row => row.path)), metadata = new Map()
  assert.ok(paths.size === wanted.length && paths.size <= 50)
  let date
  const stream = Readable.from([input]).pipe(createGunzip())
  for await (const line of createInterface({ input: stream })) {
    if (!date) date = line.match(/^# Date of update\s*:\s*(\d{14})\s*$/)?.[1]
    if (!paths.size || metadata.size === paths.size) continue
    const file = line.slice(0, line.indexOf(','))
    if (paths.has(file)) {
      const [, , , , ocean, profiler_type, institution] = line.split(',')
      assert.ok(/^[AIP]?$/.test(ocean) && /^\d{0,4}$/.test(profiler_type) && /^[A-Z0-9]{0,2}$/.test(institution))
      metadata.set(file, { ocean, profiler_type, institution })
    }
  }
  assert.ok(date && new Date(date.replace(/(....)(..)(..)(..)(..)(..)/, '$1-$2-$3T$4:$5:$6Z'))
    .toISOString().replace(/\D/g, '').slice(0, 14) === date, 'Invalid GDAC update time')
  const grid = await buildGrid(new Blob([input]))
  const { total, unlocated, counts } = grid
  if (global) {
    assert.ok(total - unlocated >= 3000000 && counts.filter(Boolean).length >= 1500,
      'Incomplete global directory')
  }
  const revision = hash(input), tiles = [], matches = []

  // Each float has a separate namespace. A compact numeric key avoids keeping
  // millions of path strings alive. An ambiguous source fails the build.
  const floats = new Map(), seen = new Set()
  for (const [id, count] of counts.entries()) {
    if (!count) continue
    const west = (id % 72) * 5 - 180, south = Math.floor(id / 72) * 5 - 90
    // Grid cells own west and south edges. Coordinates have at most six
    // decimal places. The northernmost row includes the pole.
    const box = [west, south, west + 4.9999995, south === 85 ? 90 : south + 4.9999995].join(',')
    const [summary, ...rows] = grid.query({ box, limit: count })
    assert.equal(summary.matched, count)
    assert.equal(rows.length, count)
    const data = rows.map(({ file, wmo, cycle, mode, direction, observed, lat, lon, updated }) => {
      const float = file.slice(0, file.indexOf('/profiles/'))
      if (!floats.has(float)) floats.set(float, floats.size)
      const key = ((floats.get(float) * 100000 + cycle) * 2 + (mode === 'D')) * 2 + (direction === 'D')
      assert.ok(!seen.has(key), 'Duplicate profile path')
      seen.add(key)
      if (paths.has(file)) matches.push({ file, wmo, cycle, mode, direction, observed, lat, lon,
        updated, ...metadata.get(file) })
      return [file, observed, lat, lon]
    })
    data.sort((a, b) => a[0] < b[0] ? -1 : 1)
    const bytes = gzipSync(JSON.stringify(data)), digest = hash(bytes)
    emit(id + '-' + digest.slice(0, 16) + '.bin', bytes)
    tiles.push([id, count, digest])
  }
  assert.equal(seen.size, total - unlocated)
  const manifest = { version: 1, date, revision, total, unlocated, degrees: 5, tiles }
  emit('worker.js', readFileSync(new URL('./src/nearby-index-worker.js', import.meta.url)))
  if (paths.size) emit('matches.json', JSON.stringify(matches))
  emit('index.json', JSON.stringify(manifest))
  return manifest
}

if (import.meta.main) {
  const [file, root, list, extra] = process.argv.slice(2)
  if (!root || extra) throw Error('Usage: node browser/platform/nearby-index.mjs index.gz output-root [profiles.json]')
  const out = join(root, 'nearby')
  mkdirSync(out, { recursive: true })
  const emit = (name, data) => writeFileSync(join(out, name), data)
  const data = await buildNearby(readFileSync(file), emit, list ? readJSON(list) : [], true)
  console.log('Argo GDAC', data.date, data.revision, data.total - data.unlocated, 'located in', data.tiles.length, 'tiles')
}
