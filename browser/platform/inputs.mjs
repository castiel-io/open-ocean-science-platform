// Build-time downloads require --download. The single-file build works offline.
import { existsSync, readFileSync, mkdirSync, writeFileSync } from 'node:fs'
import { createHash } from 'node:crypto'
import { basename, join } from 'node:path'
import { gzipSync } from 'node:zlib'
import { here, input, atlas } from './paths.mjs'

const revision = '585a98bc5721cbf17675b4495438c784ba4f8e87'
const profiles = JSON.parse(readFileSync(join(here, 'data/profiles.json'), 'utf8'))
const tables = [
  ['grid', 'gsw_saar_data.h', 'c70ee3416788371ffd6471bddf490e0c9173e823ce0a7b0a0880abfa21656b29'],
  ['boundaries', 'gsw_internal_const.h', '6c0ceff0c3a85fa6f4036793eb325ea61942fb58c802263cf3265755b79b56c5']
]

export const remote = Object.fromEntries(tables.map(([key, name, sha256]) =>
  [key, {
    url: 'https://raw.githubusercontent.com/TEOS-10/GSW-C/' + revision + '/' + name,
    fallback: 'https://api.github.com/repos/TEOS-10/GSW-C/contents/' + name + '?ref=' + revision,
    sha256
  }]))

export async function readInput(dir, name, url, hash, download) {
  const path = join(dir, name)
  const missing = !existsSync(path)
  if (missing && !download) throw Error('Missing ' + name + '. See browser/platform/README.md or build with --download.')
  let data
  if (missing) {
    console.log('Reading ' + url)
    for (let attempt = 1; attempt <= 3; attempt++) {
      try {
        const r = await fetch(url, { signal: AbortSignal.timeout(45000) })
        if (!r.ok) throw Error('HTTP ' + r.status + ' for ' + url)
        if (Number(r.headers.get('content-length')) > 16 * 1024 * 1024) throw Error('Unexpected length for ' + name)
        data = Buffer.from(await r.arrayBuffer())
        break
      } catch (e) {
        if (attempt === 3) throw e
        await new Promise(done => setTimeout(done, attempt * 1500))
      }
    }
  } else data = readFileSync(path)
  const digest = createHash('sha256').update(data).digest('hex')
  if (digest !== hash) throw Error('Unexpected SHA-256 for ' + name + '. See browser/platform/README.md for the reference inputs.')
  if (missing) {
    mkdirSync(dir, { recursive: true })
    writeFileSync(path, data, { flag: 'wx' })
  }
  return data
}

export async function inputs(download = false) {
  const headers = {}, demo = { names: [], files: [] }
  for (const [key, name, hash] of tables) {
    const {url} = remote[key]
    headers[key] = gzipSync(await readInput(atlas, name, url, hash, download), {level: 7}).toString('base64')
  }
  // Bound simultaneous requests and preserve the manifest's station order.
  for (let offset = 0; offset < profiles.length; offset += 4) {
    const group = profiles.slice(offset, offset + 4)
    const files = await Promise.all(group.map(({path, sha256}) =>
      readInput(input, basename(path), 'https://data-argo.ifremer.fr/dac/' + path, sha256, download)))
    group.forEach(({path}, i) => {
      demo.names.push(basename(path))
      demo.files.push(files[i].toString('base64'))
    })
  }
  return { headers, demo }
}
