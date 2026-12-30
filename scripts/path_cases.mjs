// Use a freshly built site. No external requests or precomputed ray paths.
import { readFileSync } from 'node:fs'
import { join } from 'node:path'
import { strict as assert } from 'node:assert'
import { createHash } from 'node:crypto'
import { here, scratch } from '../browser/platform/paths.mjs'

const source = file => readFileSync(join(here, file), 'utf8')
const site = file => readFileSync(join(scratch, 'site', file), 'utf8')
const name = site('index.html').match(/data-url="\.\/(worker-[a-f0-9]{16}\.js)"/)[1]
const worker = site(name)
const sha = createHash('sha256').update(worker).digest('hex')
assert.equal(name, 'worker-' + sha.slice(0, 16) + '.js')
const dispatch = new Function('self', 'fetch', worker + '\nreturn dispatch')({}, () => {
  throw Error('Unexpected network request')
})
const relief = new Function('globalThis', source('modules/relief/bundle.js') +
  '\nreturn globalThis.StationRelief')({})
const setup = new Function('pathRelief', 'StationRelief', 'externalFormats',
  ['geo-frame', 'science-scene', 'data-ui', 'path-water'].map(f => source('src/' + f + '.js')).join('\n;\n') +
  '\nreturn PathWater.setup')(JSON.parse(source('data/track-bed.json')), relief, [])
const cases = [
  ['atlantic', 1000, 3], ['pair', 1000, 3], ['arctic', 200, 0], ['arctic', 300, 0],
  ['indian', 300, 0], ['indian', 1000, 3], ['slope', 100, 5, 8000], ['slope', 100, 5, 20000]
]
const routes = {}, runs = []
for (const [id, source, angle, end] of cases) {
  const slope = id === 'slope'
  if (!routes[id]) {
    const { line, origins } = await dispatch({ action: 'pathInput', preset: slope ? 'arctic' : id })
    const { columns, bed, models, sites, origins: used } = setup(line, origins, slope)
    assert.ok(models.every(row => !row.coarse))
    routes[id] = { casts: columns, bed, slope, ids: sites.map(p => p.wmo), origins: used }
  }
  const route = routes[id]
  const range = end || route.casts.at(-1).x
  const solve = range => dispatch({ action: 'propagate', input: { ...route, source, angle, range } })
  const result = await solve(range)
  const distances = [1000, 2500, 5000, 7500, 10000, 50000, 100000, 200000, 300000, 400000]
  const stops = {}
  for (const field of ['variable', 'reference']) {
    const path = result[field]
    stops[field] = { audit: path.audit, events: path.events, checkpoints: [] }
  }
  for (const d of distances.filter(d => d < range)) {
    const partial = await solve(d)
    for (const field of ['variable', 'reference']) {
      if (d >= result[field].points.at(-1)[0]) continue
      const point = partial[field].audit.at(-1)
      assert.equal(point.stop, 'range')
      stops[field].checkpoints.push([point.x_m, point.z_m, point.time_s])
    }
  }
  runs.push({ id, source, angle, range, stops, comparison: result.comparison })
}
console.log(JSON.stringify({ routes, runs }))
