'use strict'

// Same spherical inverse and antimeridian conventions as profiles/near.mbt.
const rad = Math.PI / 180, earth = 6371
function distance(lon, lat, x, y) {
  const gap = Math.abs(lon) === 180 ? 180 - Math.abs(x) :
    Math.abs(x) === 180 ? 180 - Math.abs(lon) : Math.abs(x - lon)
  const d = Math.min(gap, 360 - gap) * rad
  if (!d || Math.abs(lat) === 90 || Math.abs(y) === 90) return earth * (Math.abs(y - lat) * rad)
  const p = lat * rad, q = y * rad
  const h = Math.cos(q) * Math.cos(d), east = Math.cos(q) * Math.sin(d)
  const north = Math.cos(p) * Math.sin(q) - Math.sin(p) * h
  const radial = Math.sin(p) * Math.sin(q) + Math.cos(p) * h
  return earth * Math.atan2(Math.sqrt(east * east + north * north), radial)
}

const digest = s => /^[0-9a-f]{64}$/.test(s)
const check = ok => { if (!ok) throw Error('Invalid spatial index') }
const cache = new Map()
let manifest, active, cachedRows = 0

async function request(path, signal) {
  const response = await fetch(path, {
    signal: AbortSignal.any([signal, AbortSignal.timeout(15000)]), credentials: 'omit',
    cache: path === 'index.json' ? 'no-cache' : 'default'
  })
  check(response.ok)
  return response
}

async function directory(signal) {
  if (manifest) return manifest
  const data = await (await request('index.json', signal)).json()
  const { date, revision, total, unlocated, tiles } = data
  check(data.version === 1 && data.degrees === 5 && digest(revision) && /^\d{14}$/.test(date))
  check(Number.isSafeInteger(total) && Number.isSafeInteger(unlocated) && unlocated >= 0)
  check(Array.isArray(tiles) && tiles.length <= 2592)
  let last = -1, sum = unlocated
  for (const [id, count, sha] of tiles) {
    check(Number.isInteger(id) && id > last && id < 2592 && digest(sha))
    check(Number.isInteger(count) && count > 0 && count <= 100000)
    sum += count
    last = id
  }
  check(total === sum)
  signal.throwIfAborted()
  return manifest = data
}

async function readTile([id, count, sha], signal) {
  if (cache.has(sha)) {
    const rows = cache.get(sha)
    cache.delete(sha)
    cache.set(sha, rows)
    return rows
  }
  const bytes = await (await request(id + '-' + sha.slice(0, 16) + '.bin', signal)).arrayBuffer()
  const hash = await crypto.subtle.digest('SHA-256', bytes)
  check(Array.from(new Uint8Array(hash), b => b.toString(16).padStart(2, '0')).join('') === sha)
  const decoded = new Blob([bytes]).stream().pipeThrough(new DecompressionStream('gzip'))
  const rows = await new Response(decoded).json()
  signal.throwIfAborted()
  check(Array.isArray(rows) && rows.length === count)
  for (const [file, time, y, x] of rows) {
    check(/^([a-z]{1,32})\/(\d{5}|\d{7})\/profiles\/[DR]\2_\d{3,5}D?\.nc$/.test(file))
    check(time === null || /^\d{14}$/.test(time))
    check(Number.isFinite(y) && Number.isFinite(x) && Math.abs(x) <= 180 && Math.abs(y) <= 90)
    check(Math.min(35, Math.floor((y + 90) / 5)) * 72 + Math.floor((x + 180) / 5) % 72 === id)
  }
  cache.set(sha, rows)
  cachedRows += rows.length
  while (cachedRows > 50000) {
    const key = cache.keys().next().value
    cachedRows -= cache.get(key).length
    cache.delete(key)
  }
  return rows
}

function rank(a, b) {
  return a.distance_km - b.distance_km || Number(b.observed) - Number(a.observed) ||
    (a.file < b.file ? -1 : a.file > b.file ? 1 : 0)
}

async function query({ id, lon, lat, radiusKm, limit = 100 }, signal) {
  check(Number.isFinite(lon) && Math.abs(lon) <= 180 && Number.isFinite(lat) && Math.abs(lat) <= 90)
  check(Number.isFinite(radiusKm) && radiusKm >= 0 && radiusKm <= 1000)
  check(Number.isInteger(limit) && limit >= 0 && limit <= 1000)
  const { tiles, revision, date } = await directory(signal)
  // Bounding rectangle of the spherical cap. Touching a pole permits all
  // longitudes. Padding only widens tile selection, never the final circle.
  const arc = radiusKm / earth, dy = arc / rad + 1e-9
  const dx = Math.abs(lat) + dy >= 90 ? 180 : Math.asin(Math.sin(arc) / Math.cos(lat * rad)) / rad + 1e-9
  const pending = tiles.filter(([i]) => {
    const delta = Math.abs(i % 72 * 5 - 177.5 - lon)
    return Math.abs(Math.floor(i / 72) * 5 - 87.5 - lat) <= dy + 2.5 &&
      Math.min(delta, 360 - delta) <= dx + 2.5
  })
  const rows = []
  let missing = 0, matched = 0
  async function load() {
    while (pending.length) {
      signal.throwIfAborted()
      let tile
      try {
        tile = await readTile(pending.pop(), signal)
      } catch {
        signal.throwIfAborted()
        missing++
        continue
      }
      for (const [file, observed, y, x] of tile) {
        const d = distance(lon, lat, x, y)
        if (d > radiusKm) continue
        matched++
        if (limit) rows.push({ file, observed, lat: y, lon: x, distance_km: d })
      }
      if (rows.length > limit) rows.sort(rank).length = limit
    }
  }
  await Promise.all(Array.from({ length: Math.min(4, pending.length) }, load))
  signal.throwIfAborted()
  if (missing) manifest = null // Revalidate after a deployment or offline request.
  for (const row of rows.sort(rank)) {
    const [, wmo, , name] = row.file.split('/')
    const cycle = parseInt(name.split('_')[1], 10)
    Object.assign(row, { wmo, cycle, mode: name[0], direction: name.endsWith('D.nc') ? 'D' : 'A' })
  }
  return { id, rows, matched, revision, date, complete: missing === 0, missing }
}

self.onmessage = async ({ data }) => {
  active?.abort()
  if (data.cancel) return
  active = new AbortController()
  const { signal } = active
  try {
    const result = await query(data, signal)
    if (!signal.aborted) self.postMessage(result)
  } catch {
    if (!signal.aborted) self.postMessage({ id: data.id, error: 'index' })
  }
}
