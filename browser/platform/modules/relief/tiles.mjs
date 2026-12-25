import assert from 'node:assert/strict'
import { createHash } from 'node:crypto'
import { readFileSync } from 'node:fs'

const read = name => readFileSync(new URL(name, import.meta.url))
const hash = bytes => createHash('sha256').update(bytes).digest('hex')

function tiles(name, size, count) {
  const { sites, sha256 } = JSON.parse(read(name + '/sites.json'))
  const bytes = read(name + (size === 2 ? '/depth.i16' : '/depth.f32'))
  assert.equal(hash(bytes), sha256)
  assert.equal(Object.keys(sites).length, count)
  let offset = 0
  const result = new Map()
  for (const [id, meta] of Object.entries(sites)) {
    const { lat, lon, w, h } = meta
    assert.ok(/^\d+\/\d+$/.test(id) && Math.abs(lat) <= 90 && Math.abs(lon) <= 180)
    assert.ok(Number.isInteger(w) && w > 1 && w % 2 === 1 && h === 97 && (size === 2 ? w === 97 : w <= 1025))
    const end = offset + w*h*size
    assert.ok(end <= bytes.length)
    const z = bytes.subarray(offset, end)
    for (let i = 0; i < z.length; i += size) {
      const d = size === 2 ? z.readInt16LE(i) : z.readFloatLE(i)
      assert.ok(d >= (size === 2 ? -9000 : 0) && d <= 12000)
    }
    result.set(id, { lat, lon, w, h, z, sha256: hash(z) })
    offset = end
  }
  assert.equal(offset, bytes.length)
  return result
}

const areas = tiles('region', 2, 49)
const local = tiles('nearby', 4, 20)
const builtin = JSON.parse(read('sites.json')).sites
assert.equal(new Set([...Object.keys(builtin), ...local.keys()]).size, areas.size)
for (const [id, { lat, lon }] of areas) {
  const tile = local.get(id) ?? builtin[id]
  assert.deepEqual([lat, lon], [tile.lat, tile.lon])
}

// The offline version embeds the context. Pages fetches one signed grid on demand.
export function regions(emit = tile => tile.z.toString('base64')) {
  return JSON.stringify(Object.fromEntries(Object.keys(builtin).map(id => [id, emit(areas.get(id))])))
}

export function reliefFor(p) {
  const id = p.wmo + '/' + p.cycle
  const tile = local.get(id)
  assert.ok(tile && Math.abs(tile.lat - p.lat) < 1e-5 && Math.abs(tile.lon - p.lon) < 1e-5, id)
  return { ...tile, z: tile.z.toString('base64'), area: areas.get(id).z.toString('base64') }
}
