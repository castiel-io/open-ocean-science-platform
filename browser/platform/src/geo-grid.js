// One texture per visible slice. Negative texels are missing. Nearest sampling
// avoids interpolating missing data or joining across a gap in the source.
const GeoGrid = (() => {
  const palette = ['193984', '147eb6', '1dbfba', 'f5dc74', 'f3763b', 'bd2441']
  const stops = palette.map(hex => 'vec3(' + hex.match(/../g).map(c => (parseInt(c, 16) / 255).toFixed(5)).join(',') + ')')
  const glsl = `
uniform sampler2D geoMap;
uniform vec4 geoOriginStep;
uniform vec2 geoSelection;
vec3 gridOcean(vec2 uv,vec3 ocean){
 if(geoSelection.y<=0.)return ocean;
 vec2 ll=(uv-.5)*vec2(360.,-180.);
 vec2 cell=(ll-geoOriginStep.xy)/geoOriginStep.zw;
 vec2 dims=vec2(textureSize(geoMap,0));
 vec2 index=floor(cell+.5);
 index=vec2(mod(index.x,dims.x),clamp(index.y,0.,dims.y-1.));
 float line=abs(cell.y-geoSelection.x)/max(fwidth(cell.y),.015);
 float t=texelFetch(geoMap,ivec2(index),0).r;
 if(t<0.)return ocean;
 const vec3 ramp[6]=vec3[6](${stops.join(',')});
 float f=clamp(t*5.,0.,5.);
 int j=min(4,int(f));
 vec3 tint=mix(ramp[j],ramp[j+1],f-float(j));
 tint=mix(tint,vec3(.95,1.,1.),.88*(1.-smoothstep(.2,1.2,line)));
 return mix(ocean,tint,.88*geoSelection.y);
}`
  let program, texture, geo, select, current, layer, lastRow, legend
  function hide() {
    if (legend && !legend.hidden) legend.hidden = true
  }
  function bind(gl, p, data, row, radius) {
    if (p !== program) {
      program = p
      geo = gl.getUniformLocation(p, 'geoOriginStep')
      select = gl.getUniformLocation(p, 'geoSelection')
      gl.uniform1i(gl.getUniformLocation(p, 'geoMap'), 8)
      texture = gl.createTexture()
      gl.activeTexture(gl.TEXTURE8)
      gl.bindTexture(gl.TEXTURE_2D, texture)
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST)
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.NEAREST)
      gl.texImage2D(gl.TEXTURE_2D, 0, gl.R32F, 1, 1, 0, gl.RED, gl.FLOAT, new Float32Array([-1]))
      gl.activeTexture(gl.TEXTURE0)
      current = null
    }
    const g = data?.grid
    if (!g || radius >= 18 || !Number.isInteger(row) || row < 0 || row >= g.layers * g.ny) {
      gl.uniform2f(select, 0, 0)
      if (!g) current = null
      hide()
      return
    }
    const frame = Math.floor(row / g.ny), y = row % g.ny
    if (current !== data || frame !== layer) {
      const n = g.nx * g.ny, pixels = new Float32Array(n)
      for (let i = 0; i < n; i++) {
        const v = data.values[frame * n + i]
        pixels[i] = !Number.isFinite(v) ? -1 : g.min === g.max ? .5 : (v - g.min) / (g.max - g.min)
      }
      gl.activeTexture(gl.TEXTURE8)
      gl.bindTexture(gl.TEXTURE_2D, texture)
      gl.texImage2D(gl.TEXTURE_2D, 0, gl.R32F, g.nx, g.ny, 0, gl.RED, gl.FLOAT, pixels)
      gl.activeTexture(gl.TEXTURE0)
      gl.uniform4f(geo, g.lon, g.lat, g.dx, g.dy)
      current = data; layer = frame; lastRow = -1
    }
    gl.uniform2f(select, y, Math.min(1, (18 - radius) / 13))
    legend ||= document.getElementById('gridLegend')
    if (!legend) return
    if (lastRow !== row) {
      lastRow = row
      const units = /^(degC|degrees?_Celsius)$/i.test(data.units) ? '°C' : data.units
      const lat = g.lat + g.dy * y
      const label = document.createElement('b'), bar = document.createElement('i'), ticks = document.createElement('span')
      label.textContent = data.name + (g.layers > 1 ? ' · 第 ' + (frame + 1) + ' / ' + g.layers + ' 层' : '') +
        ' · ' + +Math.abs(lat).toFixed(4) + '°' + (lat < 0 ? 'S' : lat > 0 ? 'N' : '')
      bar.style.background = 'linear-gradient(to right,' + palette.map(c => '#' + c).join(',') + ')'
      for (const value of [g.min, g.max]) {
        const tick = document.createElement('small')
        tick.textContent = Number(value.toPrecision(4)) + ' ' + units
        ticks.append(tick)
      }
      legend.replaceChildren(label, bar, ticks)
    }
    if (legend.hidden) legend.hidden = false
  }
  return { bind, hide, glsl }
})()
