import { createHash } from 'node:crypto'
import { readFileSync, statSync } from 'node:fs'
import { gunzipSync } from 'node:zlib'
import { check, distribution, load, rejects, sample, same, sha } from './measure_common.mjs'

const header = 'file,date,latitude,longitude,ocean,profiler_type,institution,date_update'
const maximum = 512 * 1024 * 1024

export function generatedIndex(quick) {
  const lines = [header]
  for (let i = 0; i < (quick ? 16 : 128); i++) {
    const wmo = 7000001 + i
    for (let cycle = 1; cycle <= 128; cycle++) {
      const date = new Date(Date.UTC(2024, 0, cycle)).toISOString().slice(0, 10)
      const suffix = String(cycle).padStart(3, '0') + (cycle % 4 ? '' : 'D')
      const path = 'demo/' + wmo + '/profiles/D' + wmo + '_' + suffix + '.nc'
      const lat = i === 0 ? (15 + (cycle - 117) / 1000).toFixed(3) : i === 1 ? .1 : -50 + i % 10
      const lon = i === 0 ? 2 : i === 1 ? (cycle % 2 ? 179.75 : -179.75) : 50 + i % 30
      lines.push([path, date.replaceAll('-', '') + '120000', lat, lon,
        'P', '123', 'XX', '20250101000000'].join(','))
    }
  }
  return Buffer.from(lines.join('\n') + '\n')
}

// Use a plain, expanded index on every timed path. Disk and gzip are separate costs.
function source(file, quick) {
  let raw
  if (file === undefined) raw = generatedIndex(quick)
  else if (Buffer.isBuffer(file)) raw = file
  else {
    const info = statSync(file)
    check(info.isFile() && info.size > 0 && info.size <= maximum,
      'Supply a nonempty local core index up to 512 MiB.')
    raw = readFileSync(file)
  }
  const gzip = raw[0] === 31 && raw[1] === 139
  const bytes = gzip ? gunzipSync(raw, { maxOutputLength: maximum }) : raw
  const index = new Blob([bytes])
  const edits = fixture(bytes, index)
  return { index, edits, gzip, inputSha256: sha(bytes) }
}

// Retain two rows and their offsets, even for large indexes. The original stays immutable.
function fixture(bytes, index) {
  let pos = 0, start, first, second
  while (pos < bytes.length && !second) {
    const lf = bytes.indexOf(10, pos)
    const end = lf < 0 ? bytes.length : lf
    check(end - pos <= 4096, 'Expected a core index with short ASCII rows.')
    const line = bytes.toString('utf8', pos, end).replace(/\r$/, '')
    if (line && !line.startsWith('#') && line !== header) {
      if (!first) {
        start = pos
        first = line.split(',')
      } else second = line.split(',')
    }
    pos = lf < 0 ? end : lf + 1
  }
  check(first?.length === 8 && second?.length === 8 && first[0] !== second[0] &&
    first[7] < '99991231235959', 'Need two distinct core profiles with an editable first row.')
  const wmo = first[0].split('/')[1]
  const extra = 'fixture/' + wmo + '/profiles/R' + wmo + '_99999D.nc'
  check(!bytes.includes(extra), 'Reserved insertion path already exists.')
  const newer = first.slice()
  newer[2] = '-1.25'
  newer[3] = '2.5'
  newer[7] = '99991231235959'
  const insert = [extra, '20240101000000', -1.25, 2.5, 'P', '123', 'XX', '99991231235959']
  const upsert = [newer.join(','), insert.join(',')]
  const edited = new Blob([index.slice(0, start), upsert[0], '\n', index.slice(pos),
    pos < bytes.length && bytes.at(-1) !== 10 ? '\n' : '', upsert[1], '\n'])
  const lon = Number(first[3])
  const center = (lon > 180 ? lon - 360 : lon).toFixed(6)
  const near = first[2] && first[3] ? [center, first[2], 100].join(',') : null
  return { wmo, near, edited, changes: { upsert, remove: [second[0]] }, first: first.join(',') }
}

// Count bytes materialized by the public reader, excluding slices used for structural sharing.
// The meter is used on untimed probes only.
class Meter extends Blob {
  bytes = 0
  slice(...args) {
    const chunk = super.slice(...args)
    const read = chunk.arrayBuffer.bind(chunk)
    chunk.arrayBuffer = () => {
      this.bytes += chunk.size
      return read()
    }
    return chunk
  }
}

async function measuredOpen(file, openCache) {
  const meter = new Meter([file])
  const cache = await openCache(meter)
  const directory = meter.bytes
  const body = file.size - directory
  check(directory >= 16 && body > 0, 'Cannot account for cache directory reads.')
  return { meter, cache, directory, body }
}

async function digest(file) {
  const hash = createHash('sha256')
  for await (const chunk of file.stream()) hash.update(chunk)
  return hash.digest('hex')
}

function comparable([{ scanned, ...meta }, ...rows]) {
  check(meta.kind === 'catalog' && meta.returned === rows.length &&
    scanned >= meta.matched && meta.matched >= meta.returned, 'Invalid catalog counts.')
  return [meta, ...rows]
}

async function lookup(options, api, repetitions) {
  const { index, search, grid, cache, probe } = api
  const arms = [() => search({ index, options }), () => grid.query(options),
    () => cache.query(options)]
  const first = [[], [], []], repeated = [[], [], []], scanned = []
  let baseline
  for (let r = 0; r <= repetitions; r++) {
    for (let i = 0; i < 3; i++) {
      const k = (i + r) % 3
      const rows = await sample(arms[k], (r ? repeated : first)[k])
      if (r === 0) scanned[k] = rows[0].scanned
      check(rows[0].scanned === scanned[k] && scanned[k] <= cache.total,
        'Catalog candidate count changed.')
      const normalized = comparable(rows)
      baseline ??= normalized
      same(normalized, baseline, 'Catalog rows, order or counts differ.')
    }
  }
  check(scanned[0] === cache.total, 'Stream did not visit the whole index.')
  const before = probe.meter.bytes
  same(comparable(await probe.cache.query(options)), baseline, 'Metered query changed.')
  const readBytes = probe.meter.bytes - before
  const arm = k => ({ scanned: scanned[k], firstMs: distribution(first[k]).medianMs,
    repeated: distribution(repeated[k]) })
  return { rows: baseline, summary: { matched: baseline[0].matched, returned: baseline[0].returned,
    stream: arm(0), grid: arm(1), cache: { ...arm(2), readBytes } } }
}

async function update(api, edits, repetitions) {
  const { buildCache, openCache, file, probe, cache } = api
  const { edited, changes, first, wmo } = edits
  const initial = await digest(file)
  const inc = [], full = [], replay = []
  const before = probe.meter.bytes
  const changed = await probe.cache.update(changes)
  const readBytes = probe.meter.bytes - before
  const { inserted, removed, replaced, unchanged, scanned, patch } = changed
  same([inserted, replaced, removed, unchanged], [1, 1, 1, 0], 'Unexpected edit counts.')
  const next = await measuredOpen(changed.file, openCache)
  const editedHash = await digest(changed.file)
  const bodyHash = await digest(changed.file.slice(0, next.body))
  check(editedHash !== initial && next.cache.total === cache.total, 'Unexpected edited snapshot.')
  const filter = { wmo, 'changed-from': '99991231235959', limit: 10 }
  const observed = comparable(await next.cache.query(filter))
  check(observed[0].matched >= 2, 'Edited rows missing from new snapshot.')
  for (let i = 0; i < repetitions; i++) {
    for (const incremental of i % 2 ? [true, false] : [false, true]) {
      if (incremental) {
        const result = await sample(() => cache.update(changes), inc)
        check(await digest(result.file) === editedHash, 'Incremental result changed.')
      } else {
        const rebuilt = await sample(() => buildCache(edited), full)
        const fresh = await measuredOpen(rebuilt, openCache)
        check(fresh.cache.total === cache.total &&
          await digest(rebuilt.slice(0, fresh.body)) === bodyHash, 'Rebuilt payload differs.')
        same(comparable(await fresh.cache.query(filter)), observed, 'Rebuilt query differs.')
      }
    }
    const result = await sample(() => cache.update(patch), replay)
    check(await digest(result.file) === editedHash, 'Replayed bytes differ.')
  }
  const repeated = await next.cache.update({ upsert: changes.upsert })
  check(repeated.unchanged === 2 && await digest(repeated.file) === editedHash,
    'An identical upsert changed the snapshot.')
  await rejects(() => next.cache.update(patch), /Wrong base/, 'Wrong-base patch accepted.')
  await rejects(() => next.cache.update({ upsert: [first] }), /non-newer/,
    'Stale revision accepted.')
  const bad = JSON.parse(await patch.text())
  bad[4] = (bad[4][0] === '0' ? '1' : '0') + bad[4].slice(1)
  await rejects(() => cache.update(new Blob([JSON.stringify(bad)])), /Damaged/,
    'Bad patch checksum accepted.')
  const broken = await openCache(new Blob([Uint8Array.of(0), file.slice(1)]))
  await rejects(() => broken.query({ limit: 0 }), /block/, 'Corrupt block accepted.')
  await rejects(() => openCache(file.slice(0, -1)), /trailer|directory/, 'Truncated cache accepted.')
  check(await digest(file) === initial, 'Base cache changed.')
  return { inserted, replaced, removed, unchanged, scanned, readBytes, patchBytes: patch.size,
    fullRebuild: distribution(full), incremental: distribution(inc), replay: distribution(replay),
    equalPayload: true, identicalReplay: true, intactBase: true, identicalUpserts: 2,
    rejected: ['wrongBase', 'staleRevision', 'patchChecksum', 'payloadDamage', 'truncatedCache'] }
}

export async function catalog(fileName, quick) {
  const { buildGrid, search } = await load('browser/catalog.mjs')
  const { buildCache, openCache } = await load('browser/cache.mjs')
  const { index, edits, gzip, inputSha256 } = source(fileName, quick)
  const synthetic = fileName === undefined
  const repetitions = quick ? 2 : index.size > 4 * 1024 * 1024 ? 3 : 6
  const gridBuild = [], cacheBuild = [], opening = []
  const grid = await sample(() => buildGrid(index), gridBuild)
  const file = await sample(() => buildCache(index), cacheBuild)
  const cache = await sample(() => openCache(file), opening)
  check(grid.total === cache.total, 'Grid and cache disagree on the input size.')
  const probe = await measuredOpen(file, openCache)
  const api = { buildCache, openCache, search, file, index, grid, cache, probe }
  const query = options => lookup(options, api, repetitions)
  const selective = await query({ wmo: edits.wmo, limit: 10 })
  const global = await query({ direction: 'D', limit: 0 })
  check(global.summary.cache.scanned === cache.total && global.summary.cache.readBytes === probe.body,
    'The full-read control skipped data.')
  const result = { gzip, inputSha256, inputBytes: index.size, rows: grid.total, blocks: cache.blocks,
    cacheBytes: file.size, directoryAndTrailerBytes: probe.directory,
    buildGridMs: distribution(gridBuild).medianMs, buildCacheMs: distribution(cacheBuild).medianMs,
    openCacheMs: distribution(opening).medianMs, oneFloat: selective.summary, direction: global.summary }
  if (synthetic) {
    check(cache.total === (quick ? 2048 : 16384) && selective.summary.matched === 128 &&
      selective.summary.cache.scanned === 128 && selective.summary.cache.readBytes < probe.body &&
      global.summary.matched === cache.total / 4, 'Unexpected fixture counts.')
    const near = '2,15,100'
    const time = await query({ near, limit: 100 })
    const nearest = await query({ near, order: 'distance', limit: 1 })
    check(time.rows[0].matched === 128 && time.rows[0].returned === 100 &&
      !time.rows.slice(1).some(r => r.cycle === 117) && nearest.rows[0].matched === 128 &&
      nearest.rows[1]?.cycle === 117 && nearest.rows[1]?.distance_km === 0,
      'Expected nearest cycle 117 outside the first 100 rows.')
    const crossing = lon => query({ near: lon + ',0,100', order: 'distance', limit: 10 })
    const east = await crossing(180), west = await crossing(-180)
    check(east.summary.matched === 128 && east.summary.returned === 10, 'Dateline count changed.')
    same(east.rows, west.rows, 'Dateline query depends on longitude sign.')
    result.timeLimited = time.summary
    result.nearest = nearest.summary
    result.nearestCycle = nearest.rows[1].cycle
    result.datelineEast = east.summary
    result.datelineWest = west.summary
    const missing = await query({ wmo: '7999999', limit: 10 })
    check(missing.summary.matched === 0 && missing.summary.cache.readBytes === 0 &&
      missing.summary.cache.scanned === 0, 'Absent float read data.')
    result.absentFloat = missing.summary
  } else if (edits.near) {
    const nearby = await query({ near: edits.near, order: 'distance', limit: 10 })
    check(nearby.summary.matched > 0 && nearby.rows[1]?.distance_km < 1e-6,
      'Unable to find the first position in the supplied index.')
    result.nearest = nearby.summary
  }
  result.update = await update(api, edits, repetitions)
  return result
}
