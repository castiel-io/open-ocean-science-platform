// Check the relief grid and the workbench's CPU camera functions without WebGL.
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'

const read = file => readFileSync(new URL('../' + file, import.meta.url), 'utf8')
const source = name => read('src/' + name + '.js')
const frame = new Function(source('geo-frame') + '\nreturn GeoFrame')()
const terrain = dir => JSON.parse(read('modules/relief/' + dir + 'sites.json')).sites
const sites = { ...terrain(''), ...terrain('nearby/') }
const regional = terrain('region/')
assert.equal(Object.keys(sites).length, 49)
assert.deepEqual(Object.keys(regional).sort(), Object.keys(sites).sort())
const edgeCases = [
  { lon: 179.99, lat: 0 }, { lon: -179.99, lat: -89.99 },
  { lon: 37, lat: 89.99 }, { lon: 0, lat: -90 }, { lon: 180, lat: 90 },
]
const rad = Math.PI / 180
function near(a, b, tol) {
  if (!(Math.abs(a - b) < tol)) assert.fail(a + ' vs ' + b)
}
assert.equal(frame.radiusKm, 6371)
assert.equal(frame.longitude(180), -180)
assert.equal(frame.longitude(-540.5), 179.5)
near(frame.position(0, 0, 6371 * rad, 0).lon, 1, 1e-12)
near(frame.position(0, 0, 0, 6371 * rad).lat, 1, 1e-12)
assert.equal(frame.position(7, 90, 0, 0).lon, 7)
for (const bearing of [0, 37, 90, 137, 180, 270, 359.9]) {
  for (const km of [-24, 0, 17]) {
    const { eastKm, northKm } = frame.along(bearing, km)
    const { lat, lon } = frame.position(179.99, -11, eastKm, northKm)
    const [x, v, w] = frame.normal({ lat, lon }, 179.99, -11 * rad)
    near(v, Math.cos(km / 6371), 1e-12)
    near(x, Math.sin(km / 6371) * Math.sin(bearing * rad), 1e-12)
    near(w, -Math.sin(km / 6371) * Math.cos(bearing * rad), 1e-12)
  }
}

// Check the same wall as the printed depth scale. The source is 12.6 km
// north of the grid centre, between two rows on the original coarse grids.
for (const base of ['', 'nearby/']) {
  const bytes = readFileSync(new URL('../modules/relief/' + base + 'depth.f32', import.meta.url))
  let offset = 0
  for (const [id, { w, h }] of Object.entries(terrain(base))) {
    const z = Float32Array.from({length:w*h}, (_, i) => bytes.readFloatLE(offset + 4*i))
    const g = { w, h, z }
    offset += z.byteLength
    assert.equal(frame.depth(g, 0, 0), z[z.length >> 1])
    assert.equal(frame.depth(g, 26, -22.4), z.at(-1))
    assert.equal(frame.depth(g, -26, 22.4), z[0])
    assert.equal(frame.depth(g, 0, 22.401), null)
    if (id === '6901971/1') near(frame.depth(g, 26, 12.6), 3300.3478, .001)
  }
  assert.equal(offset, bytes.length)
}

// Independent Earth-centred Cartesian basis for the ETOPO patch. A local
// displacement first follows the central meridian, then the rotated parallel.
let patchError = 0, nodes = 0
function checkFrame({ lon, lat, w, h }, dx, dy) {
  const l = lon * rad, p = lat * rad
  const east = [-Math.sin(l), Math.cos(l), 0]
  const north = [-Math.sin(p) * Math.cos(l), -Math.sin(p) * Math.sin(l), Math.cos(p)]
  const up = [Math.cos(p) * Math.cos(l), Math.cos(p) * Math.sin(l), Math.sin(p)]
  assert(w % 2 && h % 2)
  for (let j = 0; j < h; j++) for (let i = 0; i < w; i++) {
    const e = dx * (2 * i / (w - 1) - 1), n = dy * (1 - 2 * j / (h - 1))
    const q = frame.position(lon, lat, e, n)
    assert(q.lon >= -180 && q.lon < 180 && Math.abs(q.lat) <= 90)
    const a = e / 6371, b = n / 6371, c = Math.cos(q.lat * rad)
    const xyz = [c * Math.cos(q.lon * rad), c * Math.sin(q.lon * rad), Math.sin(q.lat * rad)]
    xyz.forEach((v, i) => near(v, east[i] * Math.sin(a) +
      Math.cos(a) * (north[i] * Math.sin(b) + up[i] * Math.cos(b)), 1e-12))
    const uv = frame.local(lon, lat, q)
    patchError = Math.max(patchError, Math.hypot(uv.eastKm - e, uv.northKm - n))
  }
}
for (const [key, local] of Object.entries(sites)) {
  const region = regional[key]
  assert.deepEqual([region.lon, region.lat, region.w, region.h], [local.lon, local.lat, 97, 97], key)
  checkFrame(local, 26, 22.4)
  checkFrame(region, 96, 96)
  nodes += local.w * local.h + region.w * region.h
}
for (const anchor of edgeCases) checkFrame({ ...anchor, w: 5, h: 5 }, 96, 96)
assert(patchError < 1e-8)

// Exercise the production projection, inverse and marker occlusion code with
// the same Float32 camera buffers the renderer uploads to the GPU.
function routine(file, name) {
  const js = source(file), start = js.indexOf('function ' + name + '(')
  const end = js.indexOf('\n}', start)
  assert(start >= 0 && end > start, name)
  return js.slice(start, end + 2)
}
const camera = new Function('GeoFrame', 'siteLon', 'siteLat', 'globeYaw', 'globeLat', 'flight', 'stageW', 'stageH', `
  const matrix = new Float32Array(9), offset = new Float32Array(3)
  const extent = new Float32Array(2), shift = new Float32Array(2)
  const clamp = (t, a, b) => Math.max(a, Math.min(t, b))
  const smooth = t => { t = clamp(t, 0, 1); return t*t*(3-2*t) }
  const localRadius = 6371/20, bedUniform = [0, 0, 4000], soundDepthScale = 1
  const yaw = -.3, pitch = .415, zoom = .655 + .125 * flight, dig = 0
  const markerNormals = [], targets = [], focusFlight = null, motion = null, hoverPin = null
  let radius
  ${routine('renderer', 'view')}
  ${routine('nearby', 'globePoint')}
  ${routine('motion', 'projected')}
  ${routine('picking', 'projectSites')}
  view()
  return {globePoint, projected, radius, offset, projectSites, markerNormals, targets}
`)
let hits = 0, misses = 0, pixelError = 0, views = 0
for (const { lon, lat } of [...Object.values(sites), ...edgeCases]) {
  for (const [width, height] of [[1440, 900], [390, 844]]) {
    for (const yaw of [-2.93, 0, 2.98]) for (const tilt of [-1.56, lat * rad, 1.56]) {
      for (const flight of [0, .08, .25, .4799]) {
        const cam = camera(frame, lon, lat * rad, yaw, tilt, flight, width, height)
        views++
        const { globePoint, projected, radius } = cam
        assert.equal(globePoint(-1, 0), null)
        assert.equal(globePoint(width, height + 1), null)
        if (!flight) {
          assert.equal(globePoint(0, 0), null)
          const front = globePoint(width / 2, height / 2)
          near(front.lat, tilt / rad, .00001)
          if (Math.abs(front.lat) < 89.99) near(frame.longitude(front.lon - lon + yaw / rad), 0, .001)
          const [x, v, w] = frame.normal(front, lon, lat * rad)
          cam.markerNormals.push({ x, v, w, i: 0 }, { x: -x, v: -v, w: -w, i: 1 })
          cam.projectSites()
          assert.deepEqual(cam.targets.map(t => t.i), [0])
          near(cam.targets[0].x, width / 2, .001)
          near(cam.targets[0].y, height / 2, .001)
        }
        // A translated camera exposes any shortcut assuming a centred sphere.
        if (flight === .25) cam.offset[0] += .125
        for (let x = 0; x <= width; x += 47) for (let y = 0; y <= height; y += 43) {
          const point = globePoint(x, y)
          if (!point) { misses++; continue }
          const [u, v, w] = frame.normal(point, lon, lat * rad)
          const [px, py] = projected(radius * u, radius * (v - 1), radius * w)
          pixelError = Math.max(pixelError, Math.hypot(px - x, py - y))
          hits++
        }
      }
    }
  }
}
assert(hits > 100000 && misses > 10000)
assert(pixelError < .001, pixelError)
console.log({ sites: Object.keys(sites).length, nodes, views, hits, misses, maxCssPixels: pixelError, maxPatchKm: patchError })
