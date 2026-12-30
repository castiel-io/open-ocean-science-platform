// Read actual HDF bytes through the same functions used by the workbench worker.
import assert from 'node:assert/strict'
import { readFileSync, existsSync } from 'node:fs'
import { join } from 'node:path'
import { runInThisContext } from 'node:vm'
import '../browser/platform/src/hdf.js'

const worker = readFileSync(new URL('../browser/platform/src/grid-worker.js', import.meta.url), 'utf8')
const inspect = runInThisContext('(() => {' + worker + '\nreturn gridVariable})()')
const source = name => readFileSync(join(process.argv[2], name + '.h5'))
const { variable } = globalThis.TethysHDF
const close = (a, b) => assert(Number.isFinite(a) && Math.abs(a - b) <= 1e-10, a + ' vs ' + b)

async function grids() {
  const cases = ['south', 'reverse', 'irregular', 'duplicate', 'gap', 'empty']
  for (const key of cases) {
    const bytes = source(key)
    const row = await inspect(bytes, 'temp', 'K')
    assert.deepEqual(row.originalAxes, ['time', 'depth', 'latitude', 'longitude'])
    assert.deepEqual(row.originalShape, [2, 2, 3, 6])
    assert.deepEqual(row.shape, [12, 6])
    assert.equal(row.source_units, 'degree_Celsius')
    assert.equal(row.units, 'K')
    assert.equal(row.values.length, 72)
    assert.equal(row.missing, key === 'empty' ? 72 : 4)
    row.values.forEach((v, i) => {
      if (key === 'empty' || [4, 29, 70, 71].includes(i)) assert.equal(v, null)
      else close(v, 271.15 + i / 4)
    })
    if (key === 'south' || key === 'reverse') {
      const { min, max, ...grid } = row.grid
      close(min, 271.15)
      close(max, 288.4)
      const direction = key === 'south' ? 1 : -1
      assert.deepEqual(grid, { nx: 6, ny: 3, layers: 4, lon: direction > 0 ? 0 : 300,
        lat: direction * 60, dx: direction * 60, dy: -direction * 60 })
    } else assert.equal(row.grid, undefined)
    assert.deepEqual(bytes, source(key))
  }
  await assert.rejects(() => inspect(source('south'), 'temp', 'Pa'), /HDF5/)
  return { files: cases.length, values: 72 * cases.length, mapped: 2, table_only: 4 }
}

async function official() {
  if (!existsSync(join(process.argv[2], 'tdset.h5'))) return { status: 'skipped' }
  // HDF Group h5dumpgentest.c, test files 1 and 44. Check every sample.
  for (const [name, ny] of [['dset1', 10], ['dset2', 30]]) {
    const r = await variable(source('tdset'), name)
    assert.deepEqual(r.originalShape, [ny, 20])
    assert.equal(r.values.length, ny * 20)
    r.values.forEach((v, i) => close(v, Math.floor(i / 20) + (i % 20) / (ny === 10 ? 1 : 10000)))
  }
  const sample = source('tfilters')
  const supported = ['chunked', 'compact', 'contiguous', 'deflate', 'fletcher32', 'shuffle',
    'alloc_time_early', 'alloc_time_incr', 'alloc_time_late']
  const expected = Array.from({ length: 200 }, (_, i) => i)
  for (const name of supported) {
    const r = await variable(sample, name)
    assert.deepEqual(r.originalShape, [20, 10])
    assert.deepEqual(r.values, expected)
  }
  const unsupported = ['all', 'external', 'myfilter', 'nbit', 'scaleoffset', 'szip']
  for (const name of unsupported) await assert.rejects(() => variable(sample, name), /HDF5/)
  assert.deepEqual(sample, source('tfilters'))
  return { status: 'pass', files: 2, values: 800 + 200 * supported.length, supported, unsupported }
}

async function probes() {
  const results = {}
  for (const [name, unit, base] of [['plural', 'degree_Celsius', -2],
    ['singular', 'degrees_Celsius', -2], ['kelvin', 'kelvin', 277], ['degC', 'K', 271.15]]) {
    try {
      const r = await inspect(source(name), 'temp', unit)
      assert.equal(r.units, unit)
      close(r.values[0], base)
      results[name] = 'pass'
    } catch (e) {
      results[name] = e.message
    }
  }
  if (existsSync(join(process.argv[2], 'tfilters.h5'))) {
    try {
      const r = await inspect(source('tfilters'), '', '')
      assert.deepEqual(r.values, Array.from({ length: 200 }, (_, i) => i))
      results.mixed_default = 'pass'
    } catch (e) {
      results.mixed_default = e.message
    }
  }
  return results
}

const report = process.argv[3] === 'compat' ? await probes()
  : { synthetic: await grids(), official: await official() }
console.log(JSON.stringify(report))
