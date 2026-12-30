// Shared by the command-line measurements. Only explicit messages can reach stderr.
import { createHash } from 'node:crypto'
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { pathToFileURL } from 'node:url'
import { isDeepStrictEqual } from 'node:util'

export class CheckError extends Error {}

export function check(ok, explanation) {
  if (!ok) throw new CheckError(explanation)
}

export function same(left, right, explanation) {
  check(isDeepStrictEqual(left, right), explanation)
}

export async function rejects(run, pattern, explanation) {
  try {
    await run()
  } catch (error) {
    check(pattern.test(error.message), explanation)
    return
  }
  throw new CheckError(explanation)
}

export const sha = bytes => createHash('sha256').update(bytes).digest('hex')
export const load = name => import(pathToFileURL(resolve(name)).href)
export const json = path => JSON.parse(readFileSync(path, 'utf8'))
export const engine = '_build/js/release/build/browser/engine/engine.js'
export const bulkJS = '_build/js/release/build/bulk/bulk.js'
export const bulkWasm = '_build/wasm-gc/release/build/bulk/bulk.wasm'

export const rounded = value => Number(value.toFixed(6))

// The median averages the two central values. Tail quantiles use nearest rank.
export function distribution(values) {
  check(values.length && values.every(x => Number.isFinite(x) && x >= 0),
    'No valid timing samples.')
  const sorted = values.toSorted((a, b) => a - b)
  const n = sorted.length
  const median = (sorted[Math.floor((n - 1) / 2)] + sorted[Math.floor(n / 2)]) / 2
  const at = q => rounded(sorted[Math.ceil(q * n) - 1])
  return { n, p10Ms: at(.10), medianMs: rounded(median), p95Ms: at(.95) }
}

// The validator always runs outside the timed interval.
export async function sample(run, samples) {
  const start = performance.now()
  const result = await run()
  samples.push(performance.now() - start)
  return result
}

export function checkWater(output, reference) {
  check(output.length === reference.length && output.length > 0, 'Water row count changed.')
  let largest = 0
  for (let i = 0; i < output.length; i++) {
    const a = output[i], b = reference[i]
    const delta = Math.abs(a - b)
    check(Number.isFinite(a) && Number.isFinite(b) &&
      delta <= 1e-12 * Math.max(1, Math.abs(a), Math.abs(b)), 'Water fields disagree.')
    largest = Math.max(largest, delta)
  }
  return largest
}
