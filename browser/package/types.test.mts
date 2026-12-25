// Compile from a consumer directory containing the unpacked archive.
import { analyze, buildCache, createBatchPool, evaluateBatch, fields, openCache, study, workerURL } from '@castiel-io/tethys'
import { evaluateBatch as batch, type Field } from '@castiel-io/tethys/bulk'
import { bytes, openAtlas } from '@castiel-io/tethys/argo'

const input = Float64Array.of(35, 10, 1000, 30)
const values: Float64Array = await evaluateBatch(input, { backend: 'checked', workers: 1 })
const name: Field = fields[3]
const speed: number = (await batch(input))[fields.indexOf(name)]
const pool = createBatchPool({ backend: 'js', maxJobs: 1 })
await pool.evaluate(input, { signal: new AbortController().signal })
await pool.close()
const source: URL = workerURL
const index = new Blob()
const cache = await openCache(await buildCache(index))
await cache.query({ limit: 4 })
const files = [await bytes(index)]
await analyze({ files })
const atlas = { grid: index, boundaries: index }
const session = await openAtlas(atlas)
await session.analyze({ files, levels: true })
session.close()
// @ts-expect-error Unsupported engine
await batch(input, { backend: 'gpu' })
// @ts-expect-error Only Float64Array is accepted
await evaluateBatch(new Float32Array(4))
// @ts-expect-error A session already owns an atlas
await session.analyze({ files, atlas })
// @ts-expect-error Use one catalog source at a time
await study({ index, cacheFile: index, atlas, bearing: 0, sources: [], section: [] })
