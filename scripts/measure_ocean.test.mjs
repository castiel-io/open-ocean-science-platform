// Run serially from the repository root after the documented release builds.
import test from 'node:test'
import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { fileURLToPath } from 'node:url'
import { gzipSync } from 'node:zlib'
import { checkWater, distribution } from './measure_common.mjs'
import { catalog, generatedIndex } from './measure_catalog.mjs'

const entry = fileURLToPath(new URL('measure_ocean.mjs', import.meta.url))
const run = (...args) => spawnSync(process.execPath, [entry, ...args],
  { encoding: 'utf8', timeout: 120000, windowsHide: true })

test('tails use nearest rank and the median handles ties, odd and even samples', () => {
  assert.deepEqual(distribution([4, 1, 3, 2]), { n: 4, medianMs: 2.5, p10Ms: 1, p95Ms: 4 })
  assert.deepEqual(distribution([7, 7, 0]), { n: 3, medianMs: 7, p10Ms: 0, p95Ms: 7 })
  assert.deepEqual(distribution(Array.from({ length: 20 }, (_, i) => 20 - i)),
    { n: 20, medianMs: 10.5, p10Ms: 2, p95Ms: 19 })
  for (const invalid of [[], [-1], [NaN], [Infinity]]) {
    assert.throws(() => distribution(invalid), /timing samples/)
  }
})

test('truncation, reordering, non-finite values and small but real deviations fail', () => {
  const reference = [3, .1, 1500]
  for (const invalid of [[3, .1], [.1, 3, 1500], [3, NaN, 1500],
    [3, .1, Infinity], [3, .1 + 2e-12, 1500], [3, .1, 1500.000000003]]) {
    assert.throws(() => checkWater(invalid, reference), /row count|fields disagree/)
  }
  assert.ok(checkWater([3, .1 + 1e-13, 1500.000000001], reference) > 0)
  assert.throws(() => checkWater([0], [NaN]), /fields disagree/)
})

test('two-row, gzip and CRLF inputs support mixed edits without a final newline', async () => {
  const raw = Buffer.from(generatedIndex(true).toString().split('\n').slice(0, 3).join('\r\n'))
  const before = raw.slice().toString()
  const plain = await catalog(raw, true)
  const gzip = await catalog(gzipSync(raw), true)
  assert.equal(raw.toString(), before)
  assert.equal(plain.gzip, false)
  assert.equal(gzip.gzip, true)
  assert.equal(plain.inputSha256, gzip.inputSha256)
  assert.equal(gzip.rows, 2)
  assert.equal(gzip.oneFloat.matched, 2)
  assert.equal(gzip.nearest.matched, 2)
  assert.equal(gzip.direction.matched, 0)
  assert.equal(gzip.update.identicalUpserts, 2)
  assert.equal(gzip.update.rejected.length, 5)
  await assert.rejects(catalog(Buffer.from('bad'), true), /two distinct/)
})

test('smoke run exercises all fields, both pools and the public track index', () => {
  const path = 'browser/platform/data/tracks.txt'
  const { status, stdout, stderr } = run('--quick', '--index', path)
  assert.equal(status, 0)
  assert.equal(stderr, '')
  assert.equal(stdout.includes(path), false)
  assert.doesNotMatch(stdout, /(?:[A-Za-z]:[\\/]|\/(?:Users|home|tmp)\/|\.nc"|\.txt")/i)
  const r = JSON.parse(stdout)
  assert.equal(r.mode, 'smoke')
  assert.equal(r.water.rows, 2048)
  assert.equal(r.water.fieldsPerBatch, 2048 * 7)
  assert.equal(r.water.js.solve.n, 4)
  assert.equal(r.water.wasmGC.solve.n, 4)
  for (const pool of [r.workers.wasmGC, r.workers.checked]) {
    assert.equal(pool.oneShotTwo.n, 2)
    assert.equal(pool.cancellationAndRecovery, true)
    assert.equal(pool.closed, true)
  }
  assert.equal(r.catalog.nearestCycle, 117)
  assert.equal(r.catalog.absentFloat.cache.readBytes, 0)
  assert.equal(r.catalog.direction.cache.scanned, 2048)
  assert.equal(r.localCatalog.rows, 2458)
  assert.equal(r.localCatalog.oneFloat.matched, 116)
  assert.equal(r.localCatalog.nearest.matched, 17)
  assert.equal(r.localCatalog.direction.matched, 5)
  assert.equal(r.localCatalog.update.equalPayload, true)
  assert.equal(r.localCatalog.update.identicalReplay, true)
})

test('a missing input and unknown flags fail without echoing paths or partial results', () => {
  const sentinel = 'DO-NOT-PRINT-TH1S'
  for (const args of [['--' + sentinel], ['--science', '--cache', sentinel], ['--cache', sentinel]]) {
    const { status, stdout, stderr } = run(...args)
    assert.equal(status, 1)
    assert.equal(stdout, '')
    assert.match(stderr, /^Measurement failed during /)
    assert.equal(stderr.includes(sentinel), false)
    assert.equal(stderr.trim().split('\n').length, 1)
  }
})
