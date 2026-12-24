import { fileURLToPath } from 'node:url'
import { join, resolve } from 'node:path'
import { execFileSync } from 'node:child_process'

export const here = fileURLToPath(new URL('.', import.meta.url))
export const root = resolve(process.env.TETHYS_ROOT || join(here, '../..'))
export const scratch = join(root, '_build', 'platform')
export const input = resolve(process.env.TETHYS_INPUT || join(scratch, 'inputs'))
export const atlas = resolve(process.env.TETHYS_ATLAS || input)
export function compile(pkg, target, cwd = root) {
  const moon = process.env.MOON_BIN || (process.env.MOON_HOME ? join(process.env.MOON_HOME, 'bin', 'moon') : 'moon')
  execFileSync(moon, ['build', pkg, '--target', target, '--release', '--frozen', '-j', '3'],
    { cwd, stdio: 'inherit' })
}
