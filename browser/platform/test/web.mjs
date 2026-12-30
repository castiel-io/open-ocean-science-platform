// Exercise the published entry point and its actual worker, without a network.
import { regions } from '../modules/relief/tiles.mjs'
import assert from 'node:assert/strict'
import { createHash } from 'node:crypto'
import { readFileSync, readdirSync } from 'node:fs'
import { join } from 'node:path'
import { scratch } from '../paths.mjs'
import { gzipSync } from 'node:zlib'
import { remote } from '../inputs.mjs'

const dir = join(scratch, 'site')
const read = name => readFileSync(join(dir, name))
const html = read('index.html').toString()
const names = ['index.html', 'LICENSE.txt']
assert.match(html, /href="\.\/LICENSE\.txt"/)
assert.doesNotMatch(html, /__EARTH__|\/\*WORKER\*\/|\/\*JS\*\//)
function asset(prefix, ext, attr) {
  const name = html.match(new RegExp(attr + '="\\./(' + prefix + '-[a-f0-9]{16}\\.' + ext + ')"'))?.[1]
  assert.ok(name, 'Missing site asset ' + prefix)
  names.push(name)
  const bytes = read(name)
  const hash = createHash('sha256').update(bytes).digest('hex').slice(0, 16)
  assert.equal(name, prefix + '-' + hash + '.' + ext)
  return bytes
}
const app = asset('app', 'js', 'src')
const earth = asset('earth', 'bin', 'data-url')
const worker = asset('worker', 'js', 'data-url')
assert.ok(html.includes(regions(({ sha256, z }) => {
  const file = 'region-' + sha256 + '.bin'
  names.push(file)
  assert.deepEqual(read(file), z)
  return sha256
})))
if (process.env.GITHUB_ACTIONS) assert.deepEqual(readdirSync(dir).sort(), names.sort())

const release = readFileSync(join(scratch, 'release', 'Tethys.html'), 'utf8')
for (const bytes of [app, worker, read('LICENSE.txt')]) {
  assert.ok(release.includes(bytes.toString().replace(/<\/script/gi, '<\\/script')))
}
assert.ok(release.includes(regions()))
assert.ok(release.includes(earth.toString('base64')))
assert.match(release, /id="worker" type="text\/plain" data-atlas="remote"/)
assert.doesNotMatch(release, /<script src=|data-nearby=|data-url=|href="\.\//)

const dispatch = new Function('self', 'fetch', worker + '\nreturn dispatch')({}, () => {
  throw Error('Unexpected network request on startup')
})
const data = await dispatch({action: 'init'})
assert.equal(data.check.checked, 3067)
assert.equal(data.check.wasm, true)
assert.equal(data.profiles.length, 31)
assert.equal(new Set(data.profiles.map(p => [p.lon, p.lat].join(','))).size, 29)
assert.equal(data.names.length, 30)
assert.equal(data.rejected.length, 1099)
// A release opened offline must solve the built-in routes without a
// salinity atlas. The slope reuses the Arctic line's first water column.
for (const [preset, n] of Object.entries({ atlantic: 3, pair: 2, arctic: 2, indian: 2 })) {
  const { line, origins } = await dispatch({ action: 'pathInput', preset })
  assert.equal(origins.length, n)
  assert.equal(line.sites.length, n)
  assert.ok(line.total.time_span_h <= 24)
  for (const station of line.sites) {
    assert.ok(station.rows.length > 1)
    assert.ok(station.rows.every(r => r.c > 1300 && Number.isFinite(r.t) && r.s >= 0))
    assert.deepEqual(Object.keys(station.rows[0]).sort(), ['c', 'gap', 'level', 's', 't', 'z'])
  }
}
await assert.rejects(dispatch({ action: 'pathInput', preset: 'constructor' }))
// Exercise both byte limits on a small fixture, including exact equality.
// The worker uses 512 MiB. Avoid allocating that much in a regression test.
{
  const { buildGrid, directoryLimit } = new Function('self', worker +
    '\nreturn {buildGrid,directoryLimit}')({})
  const index = readFileSync(new URL('../data/tracks.txt', import.meta.url))
  const raw = new Blob([index])
  const gz = new Blob([gzipSync(index)])
  assert.ok(gz.size < raw.size - 1)
  assert.equal(directoryLimit, 512 * 1024 * 1024)
  for (const file of [raw, gz]) {
    assert.equal((await buildGrid(file, raw.size)).total, 2458)
    await assert.rejects(buildGrid(file, raw.size - 1), /Catalog file too large/)
  }
  await assert.rejects(buildGrid(gz, gz.size - 1), /Catalog file too large/)
  await dispatch({action: 'index', kind: 'index', file: gz})
  await assert.rejects(dispatch({action: 'index', kind: 'index', file: new Blob([gzipSync('bad')])}))
  const [summary] = await dispatch({action: 'search', src: 'loaded', options: {}})
  assert.equal(summary.matched, 2458)
}
// Use short synthetic fixtures here so this test can run offline.
const fixture = Object.fromEntries(Object.entries(remote).map(([key, entry]) => [
  key, { ...entry, sha256: createHash('sha256').update(key).digest('hex') }
]))
const load = new Function('self', 'fetch', 'caches', worker + '\nreturn remoteAtlas')({}, async (url, options) => {
  assert.equal(options.credentials, 'omit')
  if (url === remote.grid.url) return new Response('grid')
  if (url === remote.boundaries.url) return new Response('', { status: 503 })
  assert.equal(url, remote.boundaries.fallback)
  assert.equal(options.headers.Accept, 'application/vnd.github.raw+json')
  return new Response('boundaries')
}, undefined)
const tables = await load(fixture)
assert.equal(await tables.grid.text(), 'grid')
assert.equal(await tables.boundaries.text(), 'boundaries')
await assert.rejects(load({ ...fixture, boundaries: remote.boundaries }), /GSW-C/)
console.log('Site assets and offline demo verified:', data.backend, data.check.checked, 'levels')

// Exercise the exact oxygen kernels embedded in the published app.
const ocean = readFileSync(new URL('../modules/oceanlab/bundle.js', import.meta.url), 'utf8')
assert.ok(app.includes(ocean))
const labs = {}
new Function('globalThis', ocean)(labs)
const oxygen = labs.oceanLabs.find(lab => lab.id === 'oxygen')
function measured(kind, gap = 60, threshold = 2) {
  const r = oxygen.calc({kind, threshold, gap})
  const p = r.download.oxygenProfile
  assert.equal(p.wmo, kind)
  assert.equal(p.accepted + p.rejected.length + p.unsampled, p.slots)
  assert.equal(p.coverage.reduce((n, s) => n + s.count, 0), p.levels.length)
  for (const [i, row] of p.levels.entries()) {
    assert.equal(row.index, r.anchor.rows[i].level)
    assert.equal(row.hypoxic, row.oxygen_mg_l < threshold)
    for (const c of r.charts) assert.equal(c.series[0].points[i][2], r.anchor.rows[i].breakBefore)
  }
  assert.equal(r.focus.minimum.index, p.minimum.index)
  const byIndex = new Map(p.levels.map(s => [s.index, s]))
  for (const g of p.coverage) {
    for (const [peak, key, sign] of [[g.thermocline, 'ct_c', -1], [g.pycnocline, 'sigma0_kg_m3', 1]]) {
      if (!peak) continue
      const a = byIndex.get(peak.upper_index), b = byIndex.get(peak.lower_index)
      assert.ok(a.index >= g.first.index && b.index <= g.last.index)
      assert.ok(peak.gradient > 0 && b.depth_m - a.depth_m <= gap)
      assert.equal(peak.gradient, sign * (b[key] - a[key]) / (b.depth_m - a.depth_m))
      assert.equal(peak.minimum_offset_m, g.minimum.depth_m - peak.mid_m)
      assert.equal(peak.hypoxic, (a.oxygen_mg_l + b.oxygen_mg_l) / 2 < threshold)
    }
  }
  return p
}
const sea = measured('5905091')
assert.equal(sea.accepted, 208)
assert.equal(sea.minimum.index, 131)
assert.ok(Math.abs(sea.coverage[0].layers[0].thickness_m - 1402.3985368207323) < 1e-7)
assert.equal(measured('5905091', 20).coverage[0].layers[0].thickness_m, null)
assert.equal(measured('5905142').coverage[0].layers.length, 0)
assert.equal(measured('5904106').coverage[0].layers[0].bottom_m, null)
assert.equal(measured('5904851').coverage.length, 3)
assert.ok(measured('5905091', 60, 1).coverage[0].layers[0].top_m > sea.coverage[0].layers[0].top_m)

const arabian = sea.coverage[0]
for (const peak of [arabian.thermocline, arabian.pycnocline]) {
  assert.deepEqual([peak.upper_index, peak.lower_index], [76, 79])
  assert.ok(Math.abs(peak.mid_m - 94.44482047) < 1e-7)
  assert.ok(peak.top_m < arabian.layers[0].top_m && peak.bottom_m > arabian.layers[0].top_m)
}
assert.ok(Math.abs(arabian.thermocline.gradient - 0.3168362041) < 1e-9)
assert.ok(Math.abs(arabian.pycnocline.gradient - 0.06483047777) < 1e-9)
const atlantic = measured('5905142').coverage[0]
assert.ok(Math.abs(atlantic.thermocline.mid_m - atlantic.pycnocline.mid_m - 377.6144725) < 1e-6)
const isolated = measured('5905091', 20).coverage.filter(g => g.count === 1)
assert.ok(isolated.length > 0 && isolated.every(g => g.thermocline === null && g.pycnocline === null))

const cycles = (gap=60, threshold=2) => oxygen.calc({kind:'oxygen-cycles',threshold,gap}).download.oxygenCycles
const pair = cycles()
const common = pair.comparison
assert.deepEqual([pair.earlier.cycle,pair.later.cycle],[1,2])
assert.equal(common.spans.length,1)
assert.equal(common.spans[0].rows.length,414)
assert.ok(Math.abs(common.mean_delta_mg_l + 0.0493902906766) < 1e-9)
assert.ok(Math.abs(common.spans[0].delta.thickness_m - 65.2073765554) < 1e-7)
assert.equal(cycles(20).comparison.spans[0].delta.thickness_m,null)
assert.equal(cycles(60,1).comparison.mean_delta_mg_l,common.mean_delta_mg_l)
assert.ok(cycles(5).comparison.common_m < common.common_m)

const gulf = (gap = 60, threshold = 2) => oxygen.calc({kind:'chla',threshold,gap})
const bloom = gulf()
assert.equal(bloom.peak.index,51)
assert.equal(bloom.joint.length,25)
assert.equal(bloom.download.oxygenProfile.chlorophyll.accepted,43)
assert.equal(bloom.download.oxygenProfile.accepted,69)
assert.ok(Math.abs(bloom.peak.thermocline_offset_m - 32.34995116) < 1e-7)
assert.ok(Math.abs(bloom.peak.integral_mg_m2 - 23.17551254) < 1e-7)
assert.equal(bloom.peak.hypoxia_top_offset_m,null)
assert.ok(Math.abs(gulf(60,5).peak.hypoxia_top_offset_m + 1.35608253) < 1e-7)
assert.equal(gulf(60,4.2).peak.hypoxia_top_offset_m,null)
assert.ok(gulf(5).joint.length < bloom.joint.length)
for (const c of bloom.charts) assert.deepEqual(c.series[0].points.map(p=>p[0]),bloom.joint.map(p=>p.depth_m))

const optics = labs.oceanLabs.find(lab => lab.id === 'optics')
for (const [kind, depth, offset, count] of [['bay',45.14199285,-5.51096779,214],['med',75.16483995,5.42272829,239]]) {
  const view = optics.calc({kind,fit:10,gap:5})
  const {source,analysis:a} = view.download.lightProfile
  assert.equal(a.status,'ok')
  assert.equal(a.par.length,count)
  assert.equal(source.par.samples.length + source.par.rejected.length + source.par.unsampled,source.slots)
  assert.ok(Math.abs(a.one_percent_m - depth) < 1e-7)
  assert.ok(Math.abs(a.offset_m - offset) < 1e-7)
  assert.ok(Math.abs(a.mean_kd * a.one_percent_m - Math.log(100)) < 1e-10)
  const percent = view.charts[0].series[0].points
  assert.ok(percent[a.bracket-1][1]>1 && percent[a.bracket][1]<=1)
  assert.equal(view.charts[1].series[0].points[a.peak][0],a.chla[a.peak][0])
  assert.ok(view.charts.every(c=>c.limit===view.charts[0].limit && c.marks.length===2))
  assert.equal(view.anchor.id,source.wmo)
}
