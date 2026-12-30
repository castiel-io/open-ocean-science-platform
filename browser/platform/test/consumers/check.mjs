// From this checkout: node check.mjs npm.json moon-js.json moon-wasm-gc.json moon-native.json
import { strict as assert } from 'node:assert'
import { readFileSync, statSync } from 'node:fs'
import { createHash } from 'node:crypto'

const outputs = process.argv.slice(2)
const targets = ['npm', 'moon-js', 'moon-wasm-gc', 'moon-native']
assert.equal(outputs.length, targets.length, 'Supply npm and all three MoonBit results')
// Equal results can be legitimate. Reject repeated files, including links,
// without attributing anonymous numeric arrays to a compiler or package.
const files = outputs.map(path => {
  const { dev, ino } = statSync(path, { bigint: true })
  return [dev, ino].join('/')
})
assert.equal(new Set(files).size, targets.length, 'Supply four distinct result files')
const read = path => readFileSync(path, 'utf8').replace(/^\uFEFF/, '').replaceAll('\r\n', '\n')
const source = path => read(new URL('../../' + path, import.meta.url))
const digest = text => createHash('sha256').update(text).digest('hex')
const sample = source('data/regional.json'), grid = source('data/woa-january.json')
const data = JSON.parse(sample), normals = JSON.parse(grid)
const model = source('src/regional-stats.js')
const stats = new Function(model + '\nreturn RegionalStats')()
function series(water) {
  stats.prepare(water, normals)
  return water.pressures.flatMap(pressure => stats.variables.map(field => {
    const r = stats.compare(water, { start: 2005, end: 2014, from: 2015, to: 2024, pressure, field })
    return [r.early.mean, r.late.mean, r.delta, ...r.years.map(y => y.mean)]
  }))
}
const baseline = series(data)
const fields = ['t', 'rho', 'c', 'sigma', 'z', 'alpha', 'beta']
const expected = []
for (const [i, cast] of data.casts.entries()) {
  for (const [j, row] of cast.levels.entries()) {
    if (row === null) continue
    assert.equal(row.p, data.pressures[j])
    expected.push([i, j, ...fields.map(key => row[key])])
  }
}
assert.ok(expected.length > 0)
const results = {}
for (const [index, path] of outputs.entries()) {
  const value = JSON.parse(read(path))
  const replay = JSON.parse(sample)
  assert.equal(value.length, expected.length, path)
  const maxAbsolute = Object.fromEntries(fields.map(key => [key, 0]))
  for (const [i, row] of value.entries()) {
    const ref = expected[i]
    assert.equal(row.length, ref.length)
    assert.deepEqual(row.slice(0, 2), ref.slice(0, 2))
    for (const [j, key] of fields.entries()) {
      const a = row[j + 2], b = ref[j + 2]
      assert.ok(Number.isFinite(a) && Number.isFinite(b))
      replay.casts[row[0]].levels[row[1]][key] = a
      const error = Math.abs(a - b)
      assert.ok(error <= 1e-10 * Math.max(1, Math.abs(b)), path + ' row ' + i + ' ' + key)
      maxAbsolute[key] = Math.max(error, maxAbsolute[key])
    }
  }
  const maxSeries = Object.fromEntries(stats.variables.map(k => [k, 0]))
  const computed = series(replay)
  for (const [i, seriesRow] of computed.entries()) {
    const key = stats.variables[i % stats.variables.length]
    for (const [j, v] of seriesRow.entries()) {
      const b = baseline[i][j]
      if (b === null) { assert.equal(v, null); continue }
      assert.ok(Number.isFinite(v) && Math.abs(v - b) <= 1e-10 * Math.max(1, Math.abs(b)))
      maxSeries[key] = Math.max(maxSeries[key], Math.abs(v - b))
    }
  }
  const annual = Object.fromEntries(data.pressures.map((p, i) => [p, Object.fromEntries(
    stats.variables.map((k, j) => [k, computed[i * stats.variables.length + j].slice(3)]))]))
  results[targets[index]] = { maxAbsolute, maxSeries, annual }
}
console.log(JSON.stringify({ sample: digest(sample), grid: digest(grid), model: digest(model),
  exampleVersions: { npm: '0.1.0', mooncakes: '0.3.1' }, rows: expected.length, comparisons: baseline.length, results }, null, 2))
