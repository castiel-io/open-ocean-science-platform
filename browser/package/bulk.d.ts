/** Seven consecutive output values per sample, in this order. */
export const fields: readonly [
  'ct_c', 'rho_kg_m3', 'sigma0_kg_m3', 'speed_m_s', 'alpha', 'beta', 'depth_m'
]
export type Field = typeof fields[number]
export type Backend = 'js' | 'wasm-gc' | 'checked'

export interface BatchOptions {
  /** Defaults to Wasm GC. Use checked to compare JavaScript and Wasm GC. */
  backend?: Backend
  /** 1–4 workers, default 2. */
  workers?: number
  /** 1–4096 rows, default 1024. At most 2048 chunks per job. */
  chunkRows?: number
}
export interface Cancellation { signal?: AbortSignal }
export interface PoolOptions extends BatchOptions {
  maxJobs?: number
  maxRows?: number
}
export interface PoolStats {
  state: 'open' | 'closing' | 'closed'
  jobs: number
  rows: number
  workers: number
  busy: number
  startedWorkers: number
  dispatchedChunks: number
  completedJobs: number
  failedJobs: number
}
export interface BatchPool {
  evaluate(input: Float64Array, options?: Cancellation): Promise<Float64Array>
  stats(): PoolStats
  close(): Promise<void>
}

/** Rows of Absolute Salinity (g/kg), in-situ temperature (°C), pressure (dbar)
 * and latitude (degrees). Pass a non-shared array of 1–262144 rows. */
export function evaluateBatch(input: Float64Array, options?: BatchOptions & Cancellation): Promise<Float64Array>
export function createBatchPool(options?: PoolOptions): BatchPool
