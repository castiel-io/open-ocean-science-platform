// Node 24. Pass --sst <sst.ltm.1991-2020.nc> to exercise real NOAA OI SST V2.
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import '../src/hdf.js'
const source = file => readFileSync(new URL('../src/' + file + '.js', import.meta.url), 'utf8')
const worker = new Function('TethysHDF', source('grid-worker') + '\nreturn gridVariable')
const lon = { originalAxes: ['lon'], values: [0, 90, 180, 270], units: 'degrees_east' }
const lat = { originalAxes: ['lat'], values: [-90, 0, 90], units: 'degrees_north' }
const field = {
  name: 'sst', units: 'degC', variables: ['sst', 'lat', 'lon'],
  originalShape: [2, 3, 4], originalAxes: ['time', 'lat', 'lon'],
  values: Array.from({ length: 24 }, (_, i) => i === 5 ? null : i),
}
function grid(s = field, x = lon, y = lat) {
  return worker({ variable: (_, key) => ({ sst: { ...s }, lon: x, lat: y })[key] })(null, 'sst', '')
}
const data = await grid()
assert.deepEqual(data.grid, { nx: 4, ny: 3, layers: 2, lon: 0, lat: -90, dx: 90, dy: 90, min: 0, max: 23 })
assert.equal((await grid(field, { ...lon, values: [135, 45, -45, -135] })).grid.dx, -90)
for (const args of [
  [{ ...field, units: '' }], [{ ...field, originalAxes: ['time', 'lon', 'lat'] }],
  [field, { ...lon, values: [0, 80, 180, 270] }], [field, { ...lon, values: [0, 1, 2, 3] }],
  [field, { ...lon, units: 'radians' }], [field, lon, { ...lat, values: [-20, 0, 20] }],
  [field, lon, { ...lat, values: [90, null, -90] }], [field, lon, { ...lat, units: 'degrees_east' }],
]) {
  const r = await grid(...args)
  assert(!r.grid)
  assert.equal(r.values, field.values)
}

const uploads = [], cursors = []
const gl = {
  createTexture() {}, getUniformLocation() {}, activeTexture() {}, bindTexture() {},
  texParameteri() {}, uniform4f() {}, uniform1i() {},
  uniform2f(_, row, opacity) { cursors.push([row, opacity]) },
  texImage2D(...args) { uploads.push([...args.at(-1)]) },
}
const legend = { hidden: true, replaceChildren(label) { this.text = label.textContent } }
const view = new Function('document', source('geo-grid') + '\nreturn GeoGrid')({
  getElementById: () => legend, createElement: () => ({ style: {}, append() {} }),
})
const program = {}
const draw = row => view.bind(gl, program, data, row, 2)
draw(0)
assert.equal(uploads.at(-1)[5], -1)
assert.equal(uploads.at(-1)[0], 0)
assert.match(legend.text, /90°S/)
const count = uploads.length
draw(1); draw(1); draw(2)
assert.equal(uploads.length, count)
assert.deepEqual(cursors.at(-1), [2, 1])
assert.match(legend.text, /90°N/)
draw(3)
assert.equal(uploads.length, count + 1)
assert.equal(uploads.at(-1)[11], 1)
assert.deepEqual(cursors.at(-1), [0, 1])
draw(6)
assert(legend.hidden)
assert.deepEqual(cursors.at(-1), [0, 0])
assert.equal(data.values[5], null)
console.log('Grid validation, row selection, layer caching and missing cells passed')

const index = process.argv.indexOf('--sst')
if (index >= 0) {
  const r = await worker(globalThis.TethysHDF)(readFileSync(process.argv[index + 1]), 'sst', '')
  assert.deepEqual(r.grid, { nx: 360, ny: 180, layers: 12, lon: .5, lat: 89.5,
    dx: 1, dy: -1, min: -1.7900006771087646, max: 33.99766540527344 })
  console.log('Global OI SST V2 grid: 12 layers, 180 × 360, north to south')
}
