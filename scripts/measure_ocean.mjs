// Run from the repository root after building the three release artifacts.
// No network, package installation, input edits, result files or host identifiers.
import { readFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import { parseArgs } from 'node:util'
import { CheckError, bulkJS, bulkWasm, check, engine, sha } from './measure_common.mjs'
import { generatedWater, kernelTrial, kernels, referenceOutput, workers } from './measure_water.mjs'
import { profiles, transect } from './measure_profiles.mjs'
import { catalog } from './measure_catalog.mjs'

const usage = [
  'Run node scripts/measure_ocean.mjs [--quick] [--science] [--transect] [--index FILE]',
  '  --quick              Smoke run with fewer repetitions',
  '  --science            Use nine pinned observations under _build/science',
  '  --cache DIR          Override that directory for --science',
  '  --transect           Include the pinned North Atlantic section',
  '  --platform DIR       Override _build/platform/inputs for --transect',
  '  --index FILE         Add a local Argo core index (plain or gzip)',
  '  --help               Print this help'
].join('\n')
const entry = fileURLToPath(import.meta.url)
let stage = 'arguments'

function options() {
  const flag = { type: 'boolean', default: false }
  const path = { type: 'string' }
  const { values } = parseArgs({ options: {
    quick: flag, science: flag, transect: flag, help: flag,
    index: path, cache: path, platform: path
  } })
  check(values.cache === undefined || (values.science && values.cache.length),
    'Use --cache DIR with --science.')
  check(values.platform === undefined || (values.transect && values.platform.length),
    'Use --platform DIR with --transect.')
  check(values.index === undefined || values.index.length, 'Use --index FILE.')
  return values
}

function versions() {
  const module = readFileSync('moon.mod', 'utf8')
  const version = /^version\s*=\s*"(\d+\.\d+\.\d+)"/m.exec(module)?.[1]
  check(/^name\s*=\s*"castiel-io\/tethys"/m.test(module) && version,
    'Run from the Tethys repository root.')
  const sources = ['ocean', 'common', 'water', 'profiles', 'catalog'].map(name => {
    const url = new URL('./measure_' + name + '.mjs', import.meta.url)
    return sha(readFileSync(url, 'utf8').replace(/\r\n/g, '\n'))
  })
  return { tethys: version, node: process.versions.node, v8: process.versions.v8,
    toolSha256: sha(sources.join('\n')),
    releaseSha256: { js: sha(readFileSync(bulkJS)), wasmGC: sha(readFileSync(bulkWasm)),
      engine: sha(readFileSync(engine)) } }
}

async function main() {
  check(Number(process.versions.node.split('.')[0]) >= 24, 'Use Node.js 24 or later.')
  // The parent supplies only the numeric matrix. Subprocesses never receive input paths.
  if (process.argv.length === 3 && process.argv[2] === '--kernel-trial') {
    stage = 'kernel trial'
    const { input, quick, wasmFirst } = JSON.parse(readFileSync(0, 'utf8'))
    check(typeof quick === 'boolean' && typeof wasmFirst === 'boolean' && Array.isArray(input) && input.length > 0 &&
      input.length <= 4096 * 4 && input.length % 4 === 0 && input.every(Number.isFinite),
      'Invalid kernel trial input.')
    return kernelTrial(Float64Array.from(input), quick, wasmFirst)
  }
  const { quick, help, science, cache, index, transect: section, platform } = options()
  if (help) return usage
  stage = 'release artifacts'
  const report = { schema: 1, mode: quick ? 'smoke' : 'measurement', versions: versions() }
  stage = 'pinned profiles'
  const observed = science ? await profiles(cache ?? '_build/science', quick) : null
  const input = observed?.input ?? generatedWater()
  stage = 'water reference'
  const expected = await referenceOutput(input)
  if (observed) {
    report.atlas = { ...observed.summary, sharedFields: 5, maxAbs: observed.verify(expected) }
  } else {
    check(Math.abs(expected[1] - 1031.31) < .005 && Math.abs(expected[3] - 1505.94) < .005,
      'Water reference differs from the package example.')
  }
  stage = 'water kernels'
  report.water = { input: science ? 'pinned' : 'synthetic', rows: input.length / 4,
    inputSha256: sha(JSON.stringify(Array.from(input))), ...kernels(entry, input, expected, quick) }
  stage = 'worker pools'
  report.workers = {
    wasmGC: await workers(input, expected, quick, 'wasm-gc'),
    checked: await workers(input, expected, quick, 'checked')
  }
  stage = 'synthetic catalog'
  report.catalog = await catalog(undefined, quick)
  if (index !== undefined) {
    stage = 'local catalog'
    report.localCatalog = await catalog(index, quick)
  }
  if (section) {
    stage = 'North Atlantic transect'
    report.transect = await transect(platform ?? '_build/platform/inputs', quick)
  }
  return report
}

try {
  const result = await main()
  process.stdout.write((typeof result === 'string' ? result : JSON.stringify(result, null, 2)) + '\n')
} catch (error) {
  const detail = error instanceof CheckError ? error.message :
    'Check arguments, release builds and local inputs. See --help.'
  process.stderr.write('Measurement failed during ' + stage + '. ' + detail + '\n')
  process.exitCode = 1
}
