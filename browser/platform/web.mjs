import { regions } from './modules/relief/tiles.mjs'
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import { createHash } from 'node:crypto'
import { gzipSync, gunzipSync } from 'node:zlib'
import { strict as assert } from 'node:assert'
import { root, scratch } from './paths.mjs'
import { remote } from './inputs.mjs'
import { publicCasts } from './public-casts.mjs'
import { buildRelease } from './release.mjs'

// Precompute only the fixed water columns. The runtime still solves both
// ray paths for every request. No atlas, raw profiles or ray outputs here.
async function pathInputs(headers, demo, additions) {
  const { packWorker } = await import('./pack-worker.mjs')
  const worker = packWorker({ headers, demo, additions })
  const dispatch = new Function('self', worker + '\nreturn dispatch')({})
  const code = readFileSync(new URL('./src/transect.js', import.meta.url), 'utf8')
  const { model, presetOrders } = new Function(code + '\nreturn Transect')()
  await dispatch({ action: 'init' })
  const inputs = {}
  for (const [preset, order] of Object.entries(presetOrders)) {
    const job = await dispatch({
      action: 'transect', preset, order, depths: '10,50,100,200,300,700',
      ray: '10,1000,2', bearing: 42, levels: false
    })
    const { sites, km, coverage, total } = model(job)
    assert.equal(sites.length, order.length)
    const stations = sites.map(s => {
      const { id, wmo, cycle, direction, profile, date, lat, lon, time_qc, position_qc,
        distance_km, leg_km, link, spans } = s
      const rows = s.rows.map(({ level, z, c, t, s, gap }) => ({ level, z, c, t, s, gap }))
      return { id, wmo, cycle, direction, profile, date, lat, lon, time_qc, position_qc,
        distance_km, leg_km, link, spans, rows }
    })
    const line = { sites: stations, km, coverage, total: { time_span_h: total.time_span_h } }
    inputs[preset] = gzipSync(JSON.stringify({ line, origins: job.origins })).toString('base64')
  }
  return inputs
}

// Calculate the demo on the build host. Ship only the derived values and
// anonymized casts. The browser independently checks seven physical fields.
export async function webInputs({ headers, demo, additions }) {
  const { openAtlas } = await import('../argo.mjs')
  const tables = Object.fromEntries(Object.entries(headers).map(([key, b64]) =>
    [key, gunzipSync(Buffer.from(b64, 'base64'))]))
  const session = await openAtlas(tables)
  const casts = publicCasts(demo)
  const compute = sample => session.analyze({
    files: sample.files.map(b64 => Buffer.from(b64, 'base64')),
    levels: true, compare: true, depths: [10, 50, 100, 200, 500, 700, 1000, 1500, 2000]
  })
  try {
    const rows = await compute(casts)
    assert.deepEqual(rows, await compute(demo))
    assert.equal(rows.filter(r => r.kind === 'level').length, 3067)
    casts.prepared = gzipSync(JSON.stringify(rows)).toString('base64')
    casts.pathInputs = await pathInputs(headers, casts, additions)
    return { headers: { remote }, demo: casts, additions }
  } finally {
    session.close()
  }
}

export function buildWeb({ template, code, workerCode, terrain, sources }) {
  const dir = join(scratch, 'site')
  mkdirSync(dir, { recursive: true })
  const assets = new Map()
  function asset(name, ext, content) {
    const id = createHash('sha256').update(content).digest('hex').slice(0, 16)
    const path = name + '-' + id + '.' + ext
    assets.set(path, content)
    return './' + path
  }
  const earth = asset('earth', 'bin', terrain)
  const worker = asset('worker', 'js', workerCode)
  const main = asset('app', 'js', "'use strict';\n" + code)
  const icon = template.match(/<div class="wordmark">(<svg[\s\S]*?<\/svg>)/)[1]
    .replace('<svg ', '<svg xmlns="http://www.w3.org/2000/svg" ')
  const links = [
    '<link rel="icon" href="data:image/svg+xml,' + encodeURIComponent(icon) + '">',
    '<link rel="preload" href="' + earth + '" as="fetch" crossorigin>',
    '<link rel="preload" href="' + main + '" as="script">',
    '<link rel="license" href="./LICENSE.txt">',
    '<meta name="referrer" content="no-referrer">'
  ].join('\n')
  const html = template.replace('</title>', '</title>\n' + links)
    .replace('__REGIONS__', () => regions(({ z, sha256 }) => {
      assets.set('region-' + sha256 + '.bin', z)
      return sha256
    }))
    .replace('>__EARTH__</script>', ' data-url="' + earth + '"></script>')
    .replace('>/*WORKER*/</script>', ' data-url="' + worker + '"></script>')
    .replace(/<script>\s*'use strict';\s*\/\*JS\*\/\s*<\/script>/, '<script src="' + main + '"></script>')
  assert(html.includes('src="' + main + '"') && html.includes('data-url="' + worker + '"'))
  const notices = [
    'Tethys · Open Ocean Science Platform',
    'https://github.com/castiel-io/open-ocean-science-platform/tree/main/browser/platform',
    'Source code: Apache-2.0. External data remain subject to their respective terms.',
    '观测数据由国际 Argo 计划和参与该计划的各国项目免费采集和提供。Argo 是全球海洋观测系统的一部分。',
    'Argo GDAC https://doi.org/10.17882/42182 · Demo copies omit personnel and processing notes.',
    'Altimetry data are provided by the NOAA Laboratory for Satellite Altimetry.',
    'Data sources: https://github.com/castiel-io/open-ocean-science-platform/tree/main/browser/platform/data',
    'Bathymetry: https://github.com/castiel-io/open-ocean-science-platform/blob/main/browser/platform/modules/relief/SOURCES.md',
    'NOAA and NSIDC: https://github.com/castiel-io/open-ocean-science-platform/blob/main/browser/platform/modules/earthlab/SOURCES.md',
    'GSW-C tables are read on demand from TEOS-10. McDougall and Barker (2011), Getting started with TEOS-10 and the Gibbs Seawater (GSW) Oceanographic Toolbox.',
    remote.grid.url.replace('gsw_saar_data.h', 'LICENSE'), '',
    readFileSync(join(root, 'browser/package/NOTICE'), 'utf8').replaceAll('\r\n', '\n'),
    readFileSync(join(root, 'LICENSE'), 'utf8').replaceAll('\r\n', '\n')
  ]
  assets.set('LICENSE.txt', notices.join('\n'))
  assets.set('index.html', html)
  for (const [file, content] of assets) {
    if (typeof content === 'string') {
      for (const secret of [...Object.values(sources.headers), ...sources.demo.files]) {
        if (content.includes(secret)) throw Error('Unprocessed input in ' + file)
      }
      if (/[A-Z]:[\\/]|file:\/\/|github_pat_|gh[pousr]_[a-z0-9]{20}/.test(content))
        throw Error('Unexpected local metadata in ' + file)
    }
    writeFileSync(join(dir, file), content)
    console.log(file, Buffer.byteLength(content), 'bytes')
  }
  buildRelease()
}
