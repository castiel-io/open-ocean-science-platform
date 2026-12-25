// Only the pinned GDAC examples go through this build step. Keep the originals
// intact and use the NetCDF character fill value (space) in the public copies.
import { createHash } from 'node:crypto'
import { readFileSync } from 'node:fs'
import { basename } from 'node:path'

const profiles = JSON.parse(readFileSync(new URL('data/profiles.json', import.meta.url), 'utf8'))
const keep = new Set([
  'DATA_TYPE', 'FORMAT_VERSION', 'HANDBOOK_VERSION', 'REFERENCE_DATE_TIME',
  'DATE_CREATION', 'DATE_UPDATE', 'PLATFORM_NUMBER', 'PLATFORM_TYPE', 'WMO_INST_TYPE',
  'DATA_CENTRE', 'DATA_STATE_INDICATOR', 'DATA_MODE', 'DIRECTION', 'POSITIONING_SYSTEM',
  'STATION_PARAMETERS', 'VERTICAL_SAMPLING_SCHEME', 'PARAMETER', 'SCIENTIFIC_CALIB_DATE',
  'HISTORY_STEP', 'HISTORY_DATE', 'HISTORY_ACTION', 'HISTORY_PARAMETER', 'HISTORY_QCTEST'
])

// CDF-1 stores names and attributes inline, but record variables are interleaved.
// Preserve every offset, numeric field, unit and quality flag.
function redact(data) {
  let pos = 0
  const uint = () => { const n = data.readUInt32BE(pos); pos += 4; return n }
  const padded = n => Math.ceil(n / 4) * 4
  function name() {
    const n = uint(), start = pos
    pos += padded(n)
    return data.toString('ascii', start, start + n)
  }
  function count(tag) {
    const id = uint(), n = uint()
    if (id !== tag && (id || n)) throw Error('Unexpected NetCDF list')
    return n
  }
  function attributes() {
    for (let i = count(12); i > 0; i--) {
      const key = name(), type = uint(), length = uint() * [0, 1, 1, 2, 4, 4, 8][type]
      if (type === 2 && /^(history|comment.*|decoder_version)$/i.test(key)) {
        data.fill(32, pos, pos + length)
      }
      pos += padded(length)
    }
  }
  if (uint() !== 0x43444601) throw Error('Expected CDF-1 demo')
  const records = uint()
  const dims = Array.from({length: count(10)}, () => { name(); return uint() })
  attributes()
  let stride = 0
  const spans = []
  for (let i = count(11); i > 0; i--) {
    const key = name()
    const axes = Array.from({length: uint()}, () => dims[uint()])
    attributes()
    const type = uint(), size = uint(), start = uint()
    const record = axes[0] === 0
    if (record) stride += size
    if (type === 2 && !keep.has(key) && !key.endsWith('_QC')) {
      const length = axes.reduce((n, dim) => n * (dim || 1), 1)
      if (padded(length) !== size) throw Error('Unexpected NetCDF character array')
      spans.push({start, length, record})
    }
  }
  for (const {start, length, record} of spans) {
    for (let i = 0; i < (record ? records : 1); i++) {
      const offset = start + i * stride
      data.fill(32, offset, offset + length)
    }
  }
}

export function publicCasts(demo, manifest = profiles) {
  if (demo.names.length !== manifest.length || demo.files.length !== manifest.length) {
    throw Error('Unexpected Argo demo count')
  }
  const files = manifest.map(({path, sha256}, i) => {
    const data = Buffer.from(demo.files[i], 'base64')
    if (demo.names[i] !== basename(path) || createHash('sha256').update(data).digest('hex') !== sha256) {
      throw Error('Unexpected Argo demo at index ' + i)
    }
    redact(data)
    return data.toString('base64')
  })
  return {names: [...demo.names], files}
}
