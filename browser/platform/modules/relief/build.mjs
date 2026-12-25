import {readFileSync, writeFileSync} from 'node:fs'
import {createHash} from 'node:crypto'

const path = name => new URL(name, import.meta.url)
const {sha256, sites} = JSON.parse(readFileSync(path('sites.json'), 'utf8'))
const depths = readFileSync(path('depth.f32'))
if (createHash('sha256').update(depths).digest('hex') !== sha256) throw Error('Invalid relief data')
let offset = 0
const patches = {}
for (const [id, {lat, lon, region, w, h}] of Object.entries(sites)) {
  const end = offset + w*h*4
  if (!Number.isSafeInteger(end) || end <= offset || end > depths.length) throw Error('Invalid size for '+id)
  const z = depths.toString('base64', offset, end)
  const digest = createHash('sha256').update(depths.subarray(offset,end)).digest('hex')
  patches[id] = {lat, lon, region, w, h, z, sha256:digest, source:'NOAA ETOPO 2022', resolution:'15″'}
  offset = end
}
if (offset !== depths.length) throw Error('Unused relief samples')
const decode = readFileSync(path('decode.js'), 'utf8').replaceAll('\r\n', '\n')
writeFileSync(path('bundle.js'), decode.replace('/*PACK*/', () => JSON.stringify(patches)))
console.log('StationRelief', Object.keys(patches).length, 'sites,', offset/4, 'depths')
