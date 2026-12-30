import { execFileSync } from 'node:child_process'
import { readFileSync } from 'node:fs'
import { bulkJS, bulkWasm, check, checkWater, distribution, load,
  rejects, sample, same, sha } from './measure_common.mjs'

const columns = ['ct_c', 'rho_kg_m3', 'sigma0_kg_m3', 'speed_m_s', 'alpha', 'beta', 'depth_m']

export function generatedWater() {
  const input = new Float64Array(2048 * 4)
  for (let row = 0; row < input.length / 4; row++) {
    // Start at the public package example. Vary all four fields deterministically.
    input.set([35 - (row % 19) / 20, 10 + (row % 31) / 3,
      1000 + (row * 37) % 2300, 30 - row % 96], row * 4)
  }
  return input
}

function cycle(kernel, input, output) {
  const n = input.length / 4
  const start = performance.now()
  try {
    check(kernel.openBatch(n) === n, 'Cannot open the water batch.')
    for (let i = 0; i < n; i++) {
      const k = 4 * i
      check(kernel.appendSample(input[k], input[k + 1], input[k + 2], input[k + 3]) === i + 1,
        'Kernel rejected the row sequence.')
    }
    const before = performance.now()
    const status = kernel.solveBatch()
    const solve = performance.now() - before
    check(status === n, 'Kernel rejected a valid batch.')
    for (let i = 0; i < output.length; i++) output[i] = kernel.fieldValue(i)
    return [solve, performance.now() - start]
  } finally {
    kernel.closeBatch()
  }
}

export async function referenceOutput(input) {
  const output = new Float64Array(input.length / 4 * columns.length)
  cycle(await load(bulkJS), input, output)
  return output
}

function checkInvalidBatch(kernel) {
  try {
    check(kernel.openBatch(2) === 2 && kernel.appendSample(35, 10, 1000, 30) === 1 &&
      kernel.appendSample(35, 10, 1000, 91) === 2 && kernel.solveBatch() === -2 &&
      Number.isNaN(kernel.fieldValue(0)), 'Invalid latitude leaked a partial result.')
  } finally {
    kernel.closeBatch()
  }
  check(Number.isNaN(kernel.fieldValue(0)), 'Closed batch retained a readable field.')
}

// Each invocation runs in a fresh Node process. No worker threads are used here.
export async function kernelTrial(input, quick, wasmFirst) {
  const modules = {}, first = {}, length = input.length / 4 * columns.length
  const reference = new Float64Array(length), out = new Float64Array(length)
  for (const name of wasmFirst ? ['wasm', 'js'] : ['js', 'wasm']) {
    const start = performance.now()
    modules[name] = name === 'js' ? await load(bulkJS)
      : (await WebAssembly.instantiate(readFileSync(bulkWasm))).instance.exports
    const loadMs = performance.now() - start
    const [solve, transfer] = cycle(modules[name], input, name === 'js' ? reference : out)
    first[name] = { loadMs, solve, transfer }
  }
  const { js, wasm } = modules
  const warmup = quick ? 4 : 64, rounds = quick ? 2 : 16, perBlock = quick ? 2 : 16
  const samples = { js: { solve: [], transfer: [] }, wasm: { solve: [], transfer: [] } }
  let maxAbs = checkWater(out, reference)
  for (const k of [js, wasm]) {
    checkInvalidBatch(k)
    for (let i = 0; i < warmup; i++) {
      cycle(k, input, out)
      maxAbs = Math.max(maxAbs, checkWater(out, reference))
    }
  }
  for (let i = 0; i < rounds; i++) {
    const sequence = i % 2 ? ['wasm', 'js', 'js', 'wasm'] : ['js', 'wasm', 'wasm', 'js']
    for (const name of sequence) {
      let solve = 0, transfer = 0
      for (let j = 0; j < perBlock; j++) {
        const [oneSolve, oneTransfer] = cycle(name === 'js' ? js : wasm, input, out)
        solve += oneSolve
        transfer += oneTransfer
        maxAbs = Math.max(maxAbs, checkWater(out, reference))
      }
      samples[name].solve.push(solve / perBlock)
      samples[name].transfer.push(transfer / perBlock)
    }
  }
  return { warmup, rounds, perBlock, first, samples, maxAbs,
    outputSha256: sha(JSON.stringify(Array.from(reference))) }
}

export function kernels(entry, input, expected, quick) {
  const outputSha256 = sha(JSON.stringify(Array.from(expected)))
  const trials = []
  for (let i = 0; i < (quick ? 1 : 6); i++) {
    const payload = JSON.stringify({ input: Array.from(input), quick, wasmFirst: Boolean(i % 2) })
    const result = JSON.parse(execFileSync(process.execPath, [entry, '--kernel-trial'], {
      input: payload, timeout: 120000, windowsHide: true, stdio: ['pipe', 'pipe', 'pipe']
    }))
    check(result.outputSha256 === outputSha256, 'Water output changed between processes.')
    trials.push(result)
  }
  function summary(name) {
    const lists = trials.map(t => t.samples[name])
    return {
      moduleLoad: distribution(trials.map(t => t.first[name].loadMs)),
      firstSolve: distribution(trials.map(t => t.first[name].solve)),
      firstWithInputAndReadback: distribution(trials.map(t => t.first[name].transfer)),
      solve: distribution(lists.flatMap(a => a.solve)),
      withInputAndReadback: distribution(lists.flatMap(a => a.transfer)),
      processSolveMediansMs: lists.map(a => distribution(a.solve).medianMs)
    }
  }
  const { warmup, rounds, perBlock } = trials[0]
  return { processes: trials.length, warmupBatchesPerBackend: warmup, roundsPerProcess: rounds,
    batchesPerBlock: perBlock, measuredBatchesPerBackend: trials.length * rounds * 2 * perBlock,
    fieldsPerBatch: expected.length, invalidBatchRejected: true, outputSha256,
    maxAbs: Math.max(...trials.map(t => t.maxAbs)),
    js: summary('js'), wasmGC: summary('wasm') }
}

export async function workers(input, expected, quick, backend) {
  const { createBatchPool, evaluateBatch, fields } = await load('browser/bulk.mjs')
  same(fields, columns, 'Unexpected bulk column order.')
  const common = { backend, chunkRows: 257 }
  const original = input.slice()
  const once = [], first = { 1: [], 2: [] }, hot = { 1: [], 2: [] }
  const order = [[0, 1, 2], [2, 1, 0], [1, 2, 0], [0, 2, 1], [2, 0, 1], [1, 0, 2]]
  const calls = quick ? 1 : 2
  // Each group finishes, including termination, before the next group starts.
  // The zero arm creates and closes a new two-worker pool on every call.
  for (const group of order.slice(0, quick ? 2 : order.length)) {
    for (const count of group) {
      if (count === 0) {
        for (let i = 0; i < calls; i++) {
          checkWater(await sample(() => evaluateBatch(input, { ...common, workers: 2 }), once),
            expected)
        }
        continue
      }
      const pool = createBatchPool({ ...common, workers: count })
      try {
        checkWater(await sample(() => pool.evaluate(input), first[count]), expected)
        for (let i = 0; i < calls; i++) {
          checkWater(await sample(() => pool.evaluate(input), hot[count]), expected)
        }
        check(pool.stats().startedWorkers === count, 'The requested pool size was not exercised.')
      } finally {
        await pool.close()
      }
      const s = pool.stats()
      check(s.state === 'closed' && s.jobs === 0 && s.rows === 0 && s.workers === 0 && s.busy === 0,
        'The measured pool did not release all resources.')
    }
  }
  // Exercise rejection, caller cancellation and recovery separately from timing.
  const pool = createBatchPool({ ...common, workers: 2 })
  try {
    const invalid = input.slice()
    invalid[4 * 259] = NaN
    await rejects(() => pool.evaluate(invalid), /row 259\./, 'Invalid row was not reported.')
    const controller = new AbortController()
    const dispatched = pool.stats().dispatchedChunks
    const job = pool.evaluate(input, { signal: controller.signal })
    const started = pool.stats().dispatchedChunks > dispatched
    controller.abort()
    await rejects(() => job, /abort/i, 'Cancellation was not reported.')
    check(started, 'Cancellation did not exercise a dispatched chunk.')
    checkWater(await pool.evaluate(input), expected)
  } finally {
    await pool.close()
  }
  await rejects(() => pool.evaluate(input), /closed/, 'A closed pool accepted work.')
  const s = pool.stats()
  check(s.completedJobs === 1 && s.failedJobs === 2 && !s.jobs && !s.workers && !s.rows,
    'Unexpected pool accounting after recovery.')
  same(original, input, 'Worker changed caller input.')
  return { ...common, oneShotTwo: distribution(once),
    firstOne: distribution(first[1]), firstTwo: distribution(first[2]),
    reusedOne: distribution(hot[1]), reusedTwo: distribution(hot[2]),
    invalidRow: 259, cancellationAndRecovery: true, closed: true }
}
