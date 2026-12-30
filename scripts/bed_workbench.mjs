// Invoke the existing workbench with geometry-only routes from verify_bed.py.
// No browser or solver is started. Return just the bed and its model switches.
import {readFileSync} from 'node:fs'
import {createContext, runInContext} from 'node:vm'
import {gunzipSync} from 'node:zlib'

const read = file => readFileSync('browser/platform/' + file)
const context = createContext({
  pathRelief: JSON.parse(read('data/track-bed.json')),
  earth: gunzipSync(read('data/earth.gz')),
  clamp: (x, a, b) => Math.max(a, Math.min(x, b)),
  externalFormats: [],
  atob
})
for (const source of ['modules/relief/bundle', 'src/geo-frame', 'src/science-scene',
                     'src/data-ui', 'src/path-water']) {
  runInContext(read(source + '.js').toString(), context, {filename: source})
}
const model = runInContext('geo = earth; PathWater', context)
const results = JSON.parse(readFileSync(0, 'utf8')).map(({sites, slope}) => {
  // Geometry tests only. Do not infer actual station times or water-column overlap.
  const pairs = sites.map(p => ({...p, id: p.wmo, cycle: 1, position_qc: 1,
    time_qc: 1, link: 'local', rows: [], spans: [[0, 1]]}))
  const line = {sites: pairs, km: pairs.at(-1).distance_km, total: {time_span_h: 0},
    coverage: pairs.slice(1).map(p => p.spans)}
  const {bed, models} = model.setup(line, [], slope)
  return {bed, coarse: models.map(m => !!m.coarse)}
})
process.stdout.write(JSON.stringify(results))
