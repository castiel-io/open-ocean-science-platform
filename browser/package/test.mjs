import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { copyFileSync, mkdirSync, readFileSync, rmSync } from 'node:fs'
import { join } from 'node:path'
import { pathToFileURL } from 'node:url'
import { archive, pack, sha256, sources, temporary } from './build.mjs'
import profiles from '../platform/data/profiles.json' with { type: 'json' }

const args = process.argv.slice(2)
if (args.length && (args.length !== 2 || args[0] !== '--argo'))
  throw Error('Usage: node browser/package/test.mjs [--argo path/to/D5900400_001.nc]')
const file = args.length ? readFileSync(args[1]) : undefined
if (file) {
  const reference = profiles.find(row => row.path.endsWith('/D5900400_001.nc'))
  assert.equal(sha256(file), reference.sha256, 'Unexpected Argo fixture')
}

const files = sources()
const packed = readFileSync(archive)
assert.equal(sha256(packed), sha256(pack(files)), 'Repacking changed the archive')
const listing = execFileSync('tar', ['-tzf', archive], { encoding: 'utf8' })
assert.deepEqual(listing.trim().split(/\r?\n/).sort(), [...files.keys()].map(p => 'package/' + p).sort())

const project = temporary('tethys-consumer-')
try {
  const folder = join(project, 'node_modules', '@castiel-io', 'tethys')
  mkdirSync(folder, { recursive: true })
  execFileSync('tar', ['-xzf', archive, '--strip-components=1', '-C', folder])
  for (const [path, data] of files) {
    const actual = readFileSync(join(folder, path))
    assert.equal(sha256(actual), sha256(data), path)
    console.log(sha256(actual), path)
  }
  const pkg = JSON.parse(readFileSync(join(folder, 'package.json'), 'utf8'))
  for (const key of ['dependencies', 'optionalDependencies', 'peerDependencies', 'scripts'])
    assert.equal(pkg[key], undefined)
  assert.equal(pkg.engines.node, '>=24')
  assert.equal(pkg.types, pkg.exports['.'].types)
  for (const [subpath, entry] of Object.entries(pkg.exports)) {
    assert.ok(files.has(entry.types.slice(2)))
    assert.ok(files.has(entry.default.slice(2)))
    assert.ok(entry.types.endsWith('.d.ts'), subpath)
  }
  const script = join(project, 'verify.mjs')
  copyFileSync(new URL('./verify.mjs', import.meta.url), script)
  const { verify } = await import(pathToFileURL(script))
  console.log('Node', process.version, await verify(file))
  console.log('Reproducible archive', sha256(packed), files.size, 'verified files')
} finally {
  rmSync(project, { recursive: true, force: true })
}
