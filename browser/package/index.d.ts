import type { Atlas, BinaryInput, RaySettings, ResultRow } from './argo.js'
export * from './bulk.js'
export { analyze, openAtlas } from './argo.js'
export type { Atlas, AtlasSession, BinaryInput, ProfileOptions, RaySettings, ResultRow } from './argo.js'

export const workerURL: URL
export type Series = 'waves' | 'wave-events' | 'wave-spectrum' | 'wind-power' | 'wave-power'
  | 'tides' | 'enso' | 'heat' | 'marine-heatwaves' | 'marine-extremes' | 'sst-trend'
  | 'constituents' | 'tide-selection' | 'backtest'
export function analyzeSeries(request: {
  series: Series
  files: readonly BinaryInput[]
  detail?: boolean
}): Promise<ResultRow[]>
export function checkTerrain(request: {
  file: BinaryInput
  coast?: BinaryInput
  etopo?: BinaryInput
}): Promise<ResultRow[]>
export function analyzeHydro(request: {
  files: readonly BinaryInput[]
  atlas: Atlas
  window?: string
  flow?: string
  section?: string
  front?: string
}): Promise<ResultRow[]>

export type Filters = Record<string, string | number>
export function search(request: { index: Blob; options?: Filters }): Promise<ResultRow[]>
export interface CatalogGrid {
  readonly total: number
  readonly unlocated: number
  readonly counts: readonly number[]
  query(options?: Filters): ResultRow[]
}
export function buildGrid(index: Blob): Promise<CatalogGrid>
export function buildCache(index: Blob, destination?: undefined): Promise<Blob>
export function buildCache(index: Blob, destination: WritableStream<Uint8Array>): Promise<void>
export interface CacheUpdate {
  file: Blob
  patch: Blob
  scanned: number
  inserted: number
  replaced: number
  removed: number
  unchanged: number
}
export interface CatalogCache {
  readonly total: number
  readonly blocks: number
  query(options?: Filters): Promise<ResultRow[]>
  update(changes: Blob | { upsert?: readonly string[]; remove?: readonly string[] }): Promise<CacheUpdate>
}
export function openCache(file: Blob): Promise<CatalogCache>
export type SurfaceOperation = 'view' | 'schedule' | 'patch' | 'probe' | 'slice' | 'tile' | 'sphere' | 'mesh' | 'etopo'
export function surface(request: { op: SurfaceOperation; [key: string]: unknown }): ResultRow | null

export type CatalogSource = { index: Blob; cacheFile?: never } | { index?: never; cacheFile: Blob }
export function study(request: CatalogSource & {
  sources: readonly { path: string; file: BinaryInput }[]
  atlas: Atlas
  options?: Filters
  section: readonly number[]
  science?: RaySettings
  bearing: number
  levels?: boolean
}): Promise<ResultRow[]>
export function saveStudy(rows: readonly ResultRow[]): string
export function replayStudy(request: CatalogSource & {
  snapshot: string
  files: readonly BinaryInput[]
  atlas: Atlas
}): Promise<ResultRow[]>
export function compareStudies(left: readonly ResultRow[], right: readonly ResultRow[]): {
  kind: 'study_comparison'
  depths_m: number[]
  stations: ResultRow[]
}
