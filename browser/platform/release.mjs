// Build the downloadable single file from the same checked public assets as
// Pages. Never copy the local research build, which embeds the original inputs.
import { regions } from './modules/relief/tiles.mjs'
import assert from 'node:assert/strict'
import { createHash } from 'node:crypto'
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import { scratch } from './paths.mjs'

export function buildRelease() {
  const read = name => readFileSync(join(scratch, 'site', name))
  const template = read('index.html').toString()
  function asset(prefix, ext) {
    const name = template.match(new RegExp('(?:src|data-url)="\\./(' + prefix + '-[a-f0-9]{16}\\.' + ext + ')"'))?.[1]
    assert.ok(name, 'Missing asset ' + prefix)
    const bytes = read(name)
    const digest = createHash('sha256').update(bytes).digest('hex').slice(0, 16)
    assert.equal(name, prefix + '-' + digest + '.' + ext)
    return bytes
  }
  const escape = text => text.replace(/<\/script/gi, '<\\/script')
  const app = asset('app', 'js').toString()
  const worker = asset('worker', 'js').toString()
  const earth = asset('earth', 'bin').toString('base64')
  const license = read('LICENSE.txt').toString()
  assert.ok(worker.includes('"prepared":') && worker.includes('const headers={"remote":'))
  assert.ok(license.includes('Argo GDAC') && license.includes('Apache License'))
  const html = template.replace(/ data-nearby="[a-f0-9]{64}"/, '').replace(/<link rel="preload"[^>]*>\n?/g, '')
    .replace(regions(tile => tile.sha256), () => regions())
    .replace('<link rel="license" href="./LICENSE.txt">', () =>
      '<script id="license" type="text/plain">' + escape(license) + '</script>')
    .replace(/ data-url="\.\/earth-[a-f0-9]+\.bin">/, () => '>' + earth)
    .replace(/ data-url="\.\/worker-[a-f0-9]+\.js">/, () => ' data-atlas="remote">' + escape(worker))
    .replace(/<script src="\.\/app-[a-f0-9]+\.js">/, () => '<script>' + escape(app))
  assert.doesNotMatch(html, /data-url=|<script src=|href="\.\/|rel="preload"/)
  assert.ok(html.includes('data-atlas="remote"') && html.includes('id="license"'))
  const out = join(scratch, 'release')
  mkdirSync(out, { recursive: true })
  writeFileSync(join(out, 'Tethys.html'), html)
  console.log('Public Tethys.html', Buffer.byteLength(html), 'bytes')
}

if (import.meta.main) buildRelease()
