// Keep the original CF values and dimensions intact. Only a proven, complete
// lat × lon grid gets spatial metadata. Earlier dimensions select a layer.
async function gridVariable(bytes, name, unit) {
  const r = await TethysHDF.variable(bytes, name, unit)
  const [lat, lon] = r.originalAxes.slice(-2), [ny, nx] = r.originalShape.slice(-2)
  if (!r.units || !/^(lat|latitude)$/i.test(lat) || !/^(lon|longitude)$/i.test(lon) ||
      nx < 4 || ny < 2 || nx > 2048 || ny > 2048 || !r.variables.includes(lat) || !r.variables.includes(lon)) return r
  const axis = async (key, length, north) => {
    const c = await TethysHDF.variable(bytes, key)
    const units = north ? /^degrees?_?(north|N)$/i : /^degrees?_?(east|E)$/i
    if (c.originalAxes.length !== 1 || c.originalAxes[0] !== key || !units.test(c.units) ||
        c.values.length !== length || !c.values.every(Number.isFinite)) return null
    const start = c.values[0], end = c.values.at(-1), d = (end - start) / (length - 1)
    const tol = .00004 // Coordinate rounding for float32 degrees.
    if (!d || c.values.some((v, i) => Math.abs(start + i * d - v) > tol)) return null
    if (north) {
      const edge = Math.abs(start)
      if (Math.abs(start + end) > tol ||
          Math.min(Math.abs(edge - 90), Math.abs(edge + Math.abs(d) / 2 - 90)) > tol) return null
    } else if (Math.abs(Math.abs(d) * length - 360) > tol ||
               Math.min(start, end) < -360 - tol || Math.max(start, end) > 360 + tol) return null
    return [start, d]
  }
  try {
    const x = await axis(lon, nx, false), y = await axis(lat, ny, true)
    if (x && y) {
      let min = Infinity, max = -Infinity
      for (const v of r.values) if (Number.isFinite(v)) { min = Math.min(v, min); max = Math.max(v, max) }
      const layers = r.values.length / (nx * ny)
      if (Number.isFinite(max - min) && Number.isInteger(layers) && layers > 0)
        r.grid = { nx, ny, layers, lon: x[0], lat: y[0], dx: x[1], dy: y[1], min, max }
    }
  } catch {
    // A malformed or unsupported coordinate must not suppress the independent series.
  }
  return r
}
