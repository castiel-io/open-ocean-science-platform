// This file runs unchanged in a clean Node project and an HTTP browser page.
import { analyze, createBatchPool, evaluateBatch, fields, workerURL } from '@castiel-io/tethys'

function check(ok, message) {
  if (!ok) throw Error(message)
}

function checkProfile(rows) {
  const [profile] = rows
  check(rows.length === 1 && profile.kind === 'profile' && profile.wmo === '5900400' &&
    profile.cycle === 1 && profile.status === 'included' && profile.accepted === 55 &&
    profile.slots === 55 && profile.heat_j_m2 === null, 'Unexpected Argo quality control')
}

async function checkWorker(file) {
  const worker = new Worker(workerURL, { type: 'module' })
  try {
    const reply = await new Promise((resolve, reject) => {
      worker.onmessage = event => resolve(event.data)
      worker.onerror = event => reject(Error(event.message))
      worker.onmessageerror = () => reject(Error('Invalid Argo worker reply'))
      worker.postMessage({ id: 7, files: [file] })
    })
    check(reply.id === 7 && reply.ok, 'Argo worker failed')
    checkProfile(reply.rows)
  } finally {
    worker.terminate()
  }
}

export async function verify(file) {
  if (typeof window === 'undefined') {
    const bulk = await import('@castiel-io/tethys/bulk')
    const argo = await import('@castiel-io/tethys/argo')
    check(bulk.evaluateBatch === evaluateBatch && bulk.fields === fields && argo.analyze === analyze, 'Subpaths')
  }
  check(fields.join() === 'ct_c,rho_kg_m3,sigma0_kg_m3,speed_m_s,alpha,beta,depth_m', 'Field order')
  // Regression sample. Agreement across builds does not establish physical accuracy.
  const expected = [9.872263955908611, 1031.305545497865, 26.846367429176098,
    1505.9391734960948, 0.00018516925686319383, 0.0007433224789453111, 990.8084301116036]
  const rows = Float64Array.of(35, 10, 1000, 30, 34, 12, 0, -20)
  const results = {}
  for (const backend of ['js', 'wasm-gc', 'checked']) {
    const values = await evaluateBatch(rows, { backend, chunkRows: 1 })
    check(values instanceof Float64Array && values.length === 14 && values[13] === 0 &&
      expected.every((v, i) => Math.abs(values[i] - v) <= 1e-12 * Math.max(1, Math.abs(v))),
      'Unexpected output from ' + backend)
    results[backend] = values[3]
  }
  const pool = createBatchPool({ backend: 'checked', workers: 1 })
  try {
    const bad = rows.slice()
    bad[7] = 91
    const error = await pool.evaluate(bad).then(() => null, e => e)
    check(error?.message.includes('row 1'), 'Invalid latitude was not rejected')
    check((await pool.evaluate(rows))[3] === results.checked, 'Pool did not recover')
  } finally {
    await pool.close()
  }
  if (file) {
    checkProfile(await analyze({ files: [file] }))
    results.argo = '5900400 cycle 1, 55 accepted'
    if (typeof window !== 'undefined') {
      await checkWorker(file)
      results.argoWorker = 'passed'
    }
  }
  return results
}
