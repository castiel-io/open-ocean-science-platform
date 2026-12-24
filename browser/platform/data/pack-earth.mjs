// Preserve only the 8-bit display texture. Local depth tiles use their own scale.
import { readFileSync, writeFileSync } from 'node:fs'
import { gzipSync } from 'node:zlib'
import { createHash } from 'node:crypto'

const elevations = readFileSync(process.argv[2] || new URL('earth.bin', import.meta.url))
if (createHash('sha256').update(elevations).digest('hex') !==
    '947bc7bbc45238ed2439c7a7740adf587694e233b111deec54be601c10228db0')
  throw Error('Unexpected ETOPO1 input. Check the grid and source version.')
const map = Buffer.alloc(elevations.length / 2)
for (let i = 0; i < map.length; i++) {
  const z = elevations.readUInt16LE(i * 2) - 32768
  map[i] = z >= 0 ? 160 + Math.min(95, Math.floor(Math.sqrt(z) * 1.14)) : 159 - Math.min(159, Math.floor(-z * .0205))
}
writeFileSync(new URL('earth.gz', import.meta.url), gzipSync(map, {level: 6}))
