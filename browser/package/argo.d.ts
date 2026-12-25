export type BinaryInput = Blob | ArrayBuffer | Uint8Array
export type ResultRow = Record<string, unknown>
export interface Atlas { grid: BinaryInput; boundaries: BinaryInput }
export interface RaySettings { topM: number; bottomM: number; angleDeg: number }
export interface ProfileOptions {
  files: readonly BinaryInput[]
  levels?: boolean
  compare?: boolean
  depths?: readonly number[]
  science?: boolean | RaySettings
  bearing?: number
}
export interface AtlasSession {
  analyze(options: ProfileOptions & { atlas?: never }): Promise<ResultRow[]>
  close(): void
}

/** Analyze local Argo CDF-1/2 files. Comparison, science and geocentric output require an atlas. */
export function analyze(options: ProfileOptions & { atlas?: Atlas }): Promise<ResultRow[]>
export function openAtlas(atlas: Atlas): Promise<AtlasSession>
export function bytes(input: BinaryInput, limit?: number): Promise<Uint8Array>
export function readProfiles(files: readonly BinaryInput[], atlas?: Atlas): Promise<{
  data: Uint8Array[]
  grid: string
  boundaries: string
}>
