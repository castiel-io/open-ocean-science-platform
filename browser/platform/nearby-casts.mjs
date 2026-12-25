// Run after the web build and spatial index. Only pinned, redacted casts
// and results recomputed from those same bytes may enter the static site.
import { reliefFor } from './modules/relief/tiles.mjs'
import assert from 'node:assert/strict'
import { createHash } from 'node:crypto'
import { readFileSync, writeFileSync } from 'node:fs'
import { basename, join } from 'node:path'
import { gzipSync } from 'node:zlib'
import { openAtlas } from '../argo.mjs'
import { matchesStation } from '../study.mjs'
import { readInput, remote } from './inputs.mjs'
import { publicCasts } from './public-casts.mjs'
import { atlas, here, input, scratch } from './paths.mjs'

const site = join(scratch, 'site'), dir = join(site, 'nearby')
const read = name => JSON.parse(readFileSync(name, 'utf8'))
const hash = bytes => createHash('sha256').update(bytes).digest('hex')
const manifest = read(join(here, 'data/nearby.json'))
const matches = read(join(dir, 'matches.json'))
const { revision, date } = read(join(dir, 'index.json'))
assert.equal(new Set(manifest.map(m => m.path)).size, manifest.length)
assert.equal(matches.length, manifest.length)
const tables = {}
for (const [name, {url, sha256}] of Object.entries(remote))
  tables[name] = await readInput(atlas, basename(url), url, sha256, false)
const session = await openAtlas(tables)
const analyze = file => session.analyze({ files: [file], levels: true })
const casts = []
try {
  for (const item of manifest) {
    const { path, sha256 } = item
    const entry = matches.find(r => r.file === path)
    assert.ok(entry && /^[a-z]+\/\d+\/profiles\/D\d+_\d+D?\.nc$/.test(path))
    const name = basename(path)
    const original = await readInput(process.env.TETHYS_NEARBY_INPUT || input, name,
      'https://data-argo.ifremer.fr/dac/' + path, sha256, process.argv.includes('--download'))
    const raw = original.toString('base64')
    const { files: [file] } = publicCasts({ names: [name], files: [raw] }, [item])
    const copy = Buffer.from(file, 'base64')
    const rows = await analyze(copy)
    assert.notEqual(file, raw)
    assert.deepEqual(rows, await analyze(original))
    const profiles = rows.filter(r => r.kind === 'profile')
    assert.equal(profiles.length, 1)
    const p = profiles[0], levels = rows.filter(r => r.kind === 'level')
    assert.ok(matchesStation(entry, p) && p.status === 'included' && p.accepted >= 2 &&
      p.position_qc === 1 && p.time_qc === 1 && p.accepted === levels.length)
    const bytes = gzipSync(JSON.stringify({ file, rows, relief: reliefFor(p) }))
    const bundle = hash(bytes)
    writeFileSync(join(dir, bundle + '.bin'), bytes)
    casts.push({ ...entry, sha256, public_sha256: hash(copy), bundle, levels: levels.length,
      top_m: levels[0].depth_m, bottom_m: levels.at(-1).depth_m })
  }
} finally {
  session.close()
}
const content = JSON.stringify({ revision, date, casts })
const key = hash(content)
writeFileSync(join(dir, key + '.json'), content)
const html = join(site, 'index.html')
const original = readFileSync(html, 'utf8')
const next = original.replace(/id="worker"( data-nearby="[a-f0-9]+")?/, 'id="worker" data-nearby="' + key + '"')
assert.ok(next.includes('data-nearby="' + key + '"'))
writeFileSync(html, next)
console.log(casts.length, 'verified downloads,', casts.reduce((n, c) => n + c.levels, 0), 'levels')
