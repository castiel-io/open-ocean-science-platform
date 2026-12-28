// Project the same Argo fields as the local workbench for cmd/bgc or cmd/par.
// Keep the original NetCDF-4 file intact. The projection omits other fields.
import { readFile, writeFile, stat } from 'node:fs/promises'
import './src/hdf.js'

const optical = process.argv[2] === '--par'
const [input, output, ...extra] = process.argv.slice(optical ? 3 : 2)
if (!input || !output || extra.length) throw Error('Usage: node argo-classic.mjs [--par] input.nc output.cdf')
if ((await stat(input)).size > 64 * 1024 * 1024) throw Error('File exceeds 64 MiB')
const bytes = await readFile(input)
if (!TethysHDF.detect(bytes)) throw Error('Expected NetCDF-4. Use classic files directly.')
const copy = await TethysHDF.argo(new File([bytes], input), optical)
await writeFile(output, new Uint8Array(await copy.arrayBuffer()), { flag: 'wx' })
