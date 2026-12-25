// Run in a separate project with @castiel-io/tethys@0.1.0.
// For each retained level print [cast, level, CT, density, speed, sigma0, depth, alpha, beta].
import { readFileSync } from 'node:fs'
import { evaluateBatch, fields } from '@castiel-io/tethys'

const data = JSON.parse(readFileSync(process.argv[2] ?? 'regional.json', 'utf8'))
const keys = [], samples = []
for (const [i, cast] of data.casts.entries()) {
  for (const [j, level] of cast.levels.entries()) {
    if (level === null) continue
    const row = [level.s, level.t90, level.p, cast.lat]
    if (!row.every(Number.isFinite) || level.p !== data.pressures[j]) throw Error('Invalid input level')
    keys.push([i, j])
    samples.push(...row)
  }
}
const values = await evaluateBatch(Float64Array.from(samples), { backend: 'checked' })
const columns = ['ct_c', 'rho_kg_m3', 'speed_m_s', 'sigma0_kg_m3', 'depth_m', 'alpha', 'beta'].map(k => fields.indexOf(k))
if (columns.includes(-1) || !values.every(Number.isFinite)) throw Error('Invalid output')
console.log(JSON.stringify(keys.map((key, i) => [
  ...key, ...columns.map(j => values[i * fields.length + j])
])))
