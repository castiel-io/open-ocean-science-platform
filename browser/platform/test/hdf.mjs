// Run with Node 24. Optional arguments are local copies of NOAA PSL land.nc
// and a classic GDAC core cast. No files are written or fetched.
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { deflateSync } from 'node:zlib'
import '../src/hdf.js'
const { detect, variable, argo } = globalThis.TethysHDF

// Minimal independent fixture writer using v0 superblocks, symbol tables,
// v1 object headers and v1 chunk B-trees. All numerical samples are big-endian.
const join = (...a) => Buffer.concat(a.map(v => typeof v === 'string' ? Buffer.from(v) : Buffer.from(v)))
const le = (n, size) => {
  const out = Buffer.alloc(size)
  if (size === 8) out.writeBigUInt64LE(BigInt(n))
  else out.writeUIntLE(n, 0, size)
  return out
}
const u16 = n => le(n, 2), u32 = n => le(n, 4), u64 = n => le(n, 8)
const none = Buffer.alloc(8, 255), pad = bytes => join(bytes, Buffer.alloc((8 - bytes.length % 8) % 8))
const widths = [0, 1, 1, 2, 4, 4, 8]
function type(kind, size) {
  const w = widths[kind]
  if (kind === 2) return join([0x13, 0, 0, 0], u32(size))
  if (kind === 5 || kind === 6) return join([0x11, 0x21, w * 8 - 1, 0], u32(w), u16(0), u16(w * 8),
    kind === 5 ? [23, 8, 0, 23] : [52, 11, 0, 52], u32(kind === 5 ? 127 : 1023))
  return join([0x10, 9, 0, 0], u32(w), u16(0), u16(w * 8))
}
function space(dims) { return join([1, dims.length], Buffer.alloc(6), ...dims.map(u64)) }
function attribute(name, kind, data) {
  const key = Buffer.from(name + '\0'), dt = type(kind, data.length)
  const count = data.length / widths[kind]
  const shape = space(kind === 2 || count === 1 ? [] : [count])
  return join([1, 0], u16(key.length), u16(dt.length), u16(shape.length), pad(key), pad(dt), shape, pad(data))
}
function msg(id, data) {
  const payload = pad(data)
  return join(u16(id), u16(payload.length), u32(0), payload)
}
const int = x => { const v = Buffer.alloc(4); v.writeInt32BE(x); return v }
const real = x => { const v = Buffer.alloc(4); v.writeFloatBE(x); return v }
function fixture(columns) {
  const file = Buffer.alloc(4 * 1024 * 1024)
  let p = 96
  const put = data => {
    const start = p
    p += pad(data).length
    assert(p <= file.length)
    data.copy(file, start)
    return start
  }
  const object = records => {
    const data = join(...records)
    return put(join([1, 0], u16(records.length), u32(1), u32(data.length), u32(0), data))
  }
  const rows = [], names = [Buffer.alloc(8)]
  for (const {name, shape, kind, data, attrs = [], chunk = shape, filter = 1, checksum} of columns) {
    const w = widths[kind], size = shape.reduce((n, d) => n * d, w)
    assert.equal(size, data.length)
    const messages = [msg(1, space(shape)), msg(3, type(kind, 1))]
    const elements = chunk.reduce((n, d) => n * d, 1)
    const chunks = []
    assert.deepEqual(shape.slice(1), chunk.slice(1))
    for (let row = 0; row < shape[0]; row += chunk[0]) {
      const values = Buffer.alloc(elements * w)
      const start = row * size / shape[0]
      data.copy(values, 0, start, start + values.length)
      const shuffled = Buffer.alloc(values.length)
      for (let i = 0; i < values.length; i++) shuffled[(i % w) * elements + Math.floor(i / w)] = values[i]
      const compressed = checksum ? join(shuffled, checksum) : deflateSync(shuffled)
      const address = put(compressed)
      chunks.push(join(u32(compressed.length), u32(0), u64(row), Buffer.alloc(shape.length * 8), u64(address)))
    }
    const tree = join('TREE', [1, 0], u16(chunks.length), none, none, ...chunks,
      u32(0), u32(0), ...chunk.map(u64), u64(w))
    const treeBytes = Buffer.alloc(24 + 64 * chunks[0].length + chunks[0].length - 8)
    tree.copy(treeBytes)
    messages.push(msg(11, join([2, 2], u16(2), u16(1), u16(1), u32(w), u16(filter), u16(1), u16(1), u32(6))))
    messages.push(msg(8, join([3, 2, shape.length + 1], u64(put(treeBytes)), ...chunk.map(u32), u32(w))))
    for (const attr of attrs) messages.push(msg(12, attribute(...attr)))
    const offset = names.reduce((n, b) => n + b.length, 0)
    names.push(pad(Buffer.from(name + '\0')))
    rows.push([name, join(u64(offset), u64(object(messages)), Buffer.alloc(24))])
  }
  const heapData = join(...names)
  const heap = put(join('HEAP', u32(0), u64(heapData.length), u64(1), u64(put(heapData))))
  const sorted = rows.sort(([a], [b]) => a < b ? -1 : 1)
  const symbols = put(join('SNOD', [1, 0], u16(rows.length), ...sorted.map(r => r[1]), Buffer.alloc((64 - rows.length) * 40)))
  const tree = put(join('TREE', [0, 0], u16(1), none, none, u64(0), u64(symbols), rows.at(-1)[1].subarray(0, 8), Buffer.alloc(31 * 16)))
  const root = object([msg(17, join(u64(tree), u64(heap)))])
  join([137, 72, 68, 70, 13, 10, 26, 10], [0, 0, 0, 0, 0, 8, 8, 0], u16(32), u16(16), u32(0),
    u64(0), none, u64(p), none, u64(0), u64(root), u32(1), u32(0), u64(tree), u64(heap)).copy(file)
  return file.subarray(0, p)
}

const packed = {
  name: 'temperature', shape: [3, 2], chunk: [2, 2], kind: 3,
  data: Buffer.from('00000002ffff0004fffe0070', 'hex'),
  attrs: [
    ['units', 2, Buffer.from('degree_Celsius')], ['scale_factor', 5, real(.5)],
    ['add_offset', 5, real(10)], ['_FillValue', 3, Buffer.from('ffff', 'hex')],
    ['valid_range', 3, Buffer.from('fffe0004', 'hex')],
  ],
}
const sample = fixture([packed])
assert.equal(detect(sample), true)
const t = await variable(sample)
assert.deepEqual(t.values, [10, 11, null, 12, 9, null])
assert.deepEqual(t.shape, [3, 2])
assert.equal(t.missing, 2)
assert.deepEqual((await variable(sample, 'temperature', 'K')).values, [283.15, 284.15, null, 285.15, 282.15, null])
for (const unit of ['degrees_Celsius', 'degC', 'Celsius', '°C']) {
  const r = await variable(sample, 'temperature', unit)
  assert.deepEqual(r.values, t.values)
  assert.equal(r.units, unit)
}
const fraction = fixture([{ name: 'T', shape: [1], kind: 5, data: real(1e-8),
  attrs: [['units', 2, Buffer.from('degC')]] }])
assert.deepEqual((await variable(fraction, 'T', 'degree_Celsius')).values, [Math.fround(1e-8)])
await assert.rejects(variable(sample, 'temperature', 'm'), /单位/)
await assert.rejects(variable(sample, 'unknown'), /未找到/)
await assert.rejects(variable(sample.subarray(0, -1)), /长度/)
await assert.rejects(variable(fixture([{ ...packed, filter: 4 }])), /过滤器/)
const mixed = fixture([{ ...packed, name: 'all', filter: 5 }, packed])
const chosen = await variable(mixed)
assert.equal(chosen.name, 'temperature')
assert.deepEqual(chosen.values, t.values)
assert.deepEqual(chosen.variables, ['all', 'temperature'])
await assert.rejects(variable(mixed, '/all'), /过滤器/)
const damaged = fixture([{ ...packed, name: 'first' }, packed])
damaged[96] ^= 1
await assert.rejects(variable(damaged), /Deflate/)
const broken = Buffer.from(sample)
broken[96] ^= 1
await assert.rejects(variable(broken), /Deflate/)
for (const byte of [0, 255]) {
  const data = Buffer.alloc(4, byte)
  const checked = fixture([{ name: 'x', shape: [2], kind: 3, data, filter: 3, checksum: data }])
  assert.deepEqual((await variable(checked)).values, byte ? [-1, -1] : [0, 0])
  checked[96] ^= 1
  await assert.rejects(variable(checked), /Fletcher32/)
}
await assert.rejects(argo(new File([sample], 'values.nc4')), /Argo/)
const classic = new File([Buffer.from([67, 68, 70, 1])], 'classic.nc')
assert.strictEqual(await argo(classic), classic)
console.log('HDF5 compression, shuffle, partial chunks, masks, unit conversion and refusals passed')

// Optional end-to-end tests use user-supplied public data. The mask has shape
// time × lat × lon. The compressed Argo fixture retains the unmodified fields.
const args = process.argv.slice(2)
if (args.includes('--land')) {
  const bytes = readFileSync(args[args.indexOf('--land') + 1])
  const orig = Buffer.from(bytes)
  const mask = await variable(bytes)
  assert.equal(mask.name, 'land')
  assert.deepEqual(mask.originalAxes, ['time', 'lat', 'lon'])
  assert.deepEqual(mask.originalShape, [1, 73, 144])
  assert.deepEqual(mask.shape, [73, 144])
  assert.equal(mask.values.length, 10512)
  assert(mask.values.every(x => x === 0 || x === 1))
  assert.equal(mask.values.reduce((sum, x) => sum + x, 0), 3483)
  assert.equal(mask.values.reduce((sum, x, i) => sum + x * i, 0), 18533793)
  assert.deepEqual((await variable(bytes, 'lon')).values, Array.from({ length: 144 }, (_, i) => i * 2.5))
  assert.deepEqual((await variable(bytes, 'lat')).values, Array.from({ length: 73 }, (_, i) => 90 - i * 2.5))
  assert.deepEqual(bytes, orig)
  const corrupt = Buffer.from(bytes)
  corrupt[44] ^= 1
  await assert.rejects(variable(corrupt), /元数据校验/)
  console.log('NOAA PSL land.nc: 10,512 values, 3,483 land cells, 217 coordinate values passed')
}

if (args.includes('--sst')) {
  const bytes = readFileSync(args[args.indexOf('--sst') + 1])
  const sst = await variable(bytes, 'sst')
  assert.deepEqual(sst.originalShape, [12, 180, 360])
  assert.deepEqual(sst.originalAxes, ['time', 'lat', 'lon'])
  assert.deepEqual(sst.shape, [2160, 360])
  assert.equal(sst.values.length, 777600)
  assert.equal(sst.units, 'degC')
  assert.equal(sst.values[300000], 25.475332260131836)
  const kelvin = await variable(bytes, 'sst', 'K')
  assert.equal(kelvin.values[300000], sst.values[300000] + 273.15)
  console.log('NOAA PSL OI SST V2: 777,600 values, shape, axes and temperature conversion passed')
}

function compressedCast(cdf) {
  assert.deepEqual([...cdf.subarray(0, 4)], [67, 68, 70, 1])
  let p = 8
  const number = () => { const n = cdf.readUInt32BE(p); p += 4; return n }
  const take = n => { const r = cdf.subarray(p, p + n); p += Math.ceil(n / 4) * 4; return r }
  const label = () => take(number()).toString()
  const list = (tag, read) => {
    const type = number(), length = number()
    assert(type === tag || (type === 0 && length === 0))
    return Array.from({ length }, read)
  }
  const attrs = () => list(12, () => {
    const name = label(), kind = number()
    return [name, kind, take(widths[kind] * number())]
  })
  const dims = list(10, () => [label(), number()])
  attrs()
  const vars = list(11, () => {
    const name = label(), ids = Array.from({ length: number() }, number)
    const attributes = attrs(), kind = number()
    number()
    const start = number()
    const shape = ids.map(i => dims[i][1])
    const n = shape.reduce((a, v) => a * v, widths[kind])
    const data = cdf.subarray(start, start + n)
    const needed = attributes.filter(([key]) => ['_FillValue', 'units', 'long_name'].includes(key))
    return { name, ids, kind, shape, data, attrs: [...needed, ['_Netcdf4Coordinates', 4, join(...ids.map(int))]] }
  }).filter(v => /^(DATA_TYPE|FORMAT_VERSION|REFERENCE_DATE_TIME|PLATFORM_NUMBER|VERTICAL_SAMPLING_SCHEME|CYCLE_NUMBER|DATA_MODE|DIRECTION|LATITUDE|LONGITUDE|JULD|JULD_QC|POSITION_QC|(PRES|TEMP|PSAL)_ADJUSTED(_QC|_ERROR)?)$/.test(v.name))
  assert.equal(vars.length, 22)
  const indices = new Set(vars.flatMap(v => v.ids))
  const scales = [...indices].map(i => ({
    name: dims[i][0], shape: [dims[i][1]], kind: 4, data: Buffer.alloc(dims[i][1] * 4),
    attrs: [['CLASS', 2, Buffer.from('DIMENSION_SCALE')], ['_Netcdf4Dimid', 4, int(i)]],
  }))
  return fixture([...scales, ...vars])
}

if (args.includes('--argo')) {
  const { analyze } = await import('../../argo.mjs')
  const bytes = readFileSync(args[args.indexOf('--argo') + 1])
  const compressed = compressedCast(bytes)
  const projected = await argo(new File([compressed], 'profile.nc4'))
  const run = f => analyze({ files: [f], levels: true })
  const expected = await run(bytes)
  const actual = await run(projected)
  assert.deepEqual(actual, expected)
  assert(actual.some(r => r.kind === 'profile'))
  const temp = await variable(compressed, 'TEMP_ADJUSTED')
  assert.equal(temp.units, 'degree_Celsius')
  assert.deepEqual(temp.axes, ['N_PROF', 'N_LEVELS'])
  console.log('Argo compressed round-trip:', actual.length, 'matching records')
}
