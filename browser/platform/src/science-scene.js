// Grids are resolved both by identity and by position. Never place local relief
// from a bundled cycle below imported observations acquired at another location.
let reliefMap=null,lightProgram,lightTarget,surveyTexture,profileTexture
let bedUniform=new Float32Array(4),lastBedKey='',lastPair=[],highlightBed=-1
let profileMode=0,modePeriod=0
const modeBand=new Float32Array(3)
function configureWave(data,p){
  const first=data?.modes[0],dispersion=first?.dispersion[0]
  if(dispersion?.status!=='ok'||!(dispersion.period_h>0))return
  modePeriod=dispersion.period_h
  // A single illustrative isopycnal follows the antinode. At the station
  // the phase matches the normalized first-mode curve in the plot.
  const v=first.displacement
  const j=v.reduce((best,h,i)=>Math.abs(h)>Math.abs(v[best])?i:best,0)
  const center=p.top+j*data.step_m
  const amp=.45*Math.min(center-p.top,p.bottom-center)*v[j]
  modeBand.set([center*soundDepthScale/4800,amp*soundDepthScale/4800,52/p.wavelength])
  el('caption').textContent='一阶内波 · 振幅示意 · 12 秒回放一周期（1×）'
}
// Keep downloaded grids out of observation records and their exports.
const nearbyTerrain=new WeakMap(),legacyAcoustics=new WeakSet()
function registerRelief(data){
  if(!data.relief)return
  nearbyTerrain.set(data.profiles[0],data.relief)
  delete data.relief
}
function terrainMetadata(g,p){
  const centerDepthM=g.z[g.z.length>>1],deepestObservationM=p.rows.at(-1).z
  return {source:g.source,resolution:g.resolution,datum:'EGM2008',positive:'down',
    center:{lat:g.lat,lon:g.lon},radiusKm:GeoFrame.radiusKm,centerDepthM,deepestObservationM,
    observationMinusBedM:deepestObservationM-centerDepthM,sha256:g.sha256}
}
function localMap(p){
  const g=nearbyTerrain.get(p)||StationRelief[p.id+'/'+p.cycle]
  return g&&Math.abs(p.lat-g.lat)<.00001&&Math.abs(p.lon-g.lon)<.00001?g:null
}
function initSceneData(lighting){
  lightProgram=lighting
  Region.init()
  surveyTexture=texture(6,1,1,new Uint8Array(1))
  profileTexture=texture(7,1,1,new Uint8Array(1))
  lightTarget=texture(5,1536,768,null)
}
function bakeSurvey(){
  // Render the lighting once per terrain, never on camera or timeline changes.
  const fbo=gl.createFramebuffer()
  gl.bindFramebuffer(gl.FRAMEBUFFER,fbo)
  gl.framebufferTexture2D(gl.FRAMEBUFFER,gl.COLOR_ATTACHMENT0,gl.TEXTURE_2D,lightTarget,0)
  if(gl.checkFramebufferStatus(gl.FRAMEBUFFER)!==gl.FRAMEBUFFER_COMPLETE)throw Error('无法生成地形光照')
  gl.disable(gl.DEPTH_TEST);gl.disable(gl.BLEND);gl.bindVertexArray(null)
  gl.viewport(0,0,1536,768);use(lightProgram);gl.drawArrays(gl.TRIANGLES,0,3)
  gl.bindFramebuffer(gl.FRAMEBUFFER,null);gl.deleteFramebuffer(fbo)
}
const bedCursor=new Float32Array([-1,-1,0])
const scaleByTile=new WeakMap()
function stationScale(p){
  if(!p.rows.length||topic==='multipath'&&legacyAcoustics.has(p))return 1
  const tile=localMap(p)
  if(!tile){
    // With no measured relief, fit shallow casts inside the illustrative cut.
    // Keep the original depths for the axes, physics and exported levels.
    const depth=p.rows.at(-1).z
    return p.origin?.entry.bundle&&topic!=='multipath'&&depth>0?clamp(2500/depth,1,120):1
  }
  if(!scaleByTile.has(tile)){
    let max=0
    for(const z of tile.z)max=Math.max(max,z)
    // Keep the actual grid in metres. Only the projection changes.
    scaleByTile.set(tile,max>0&&max<2100?Math.min(120,3400/max):max>6200?5300/max:1)
  }
  return scaleByTile.get(tile)
}
function configureFloor(station){
  const flat=topic==='multipath'
  const g=flat?null:localMap(station)
  const labelText=flat?'匀速平底 · '+fmt(analysis.water,0)+' m':g?'ETOPO 2022 · 15″':'示意海床'
  el('scaleNote').innerHTML=labelText+'<br>52 × 44.8 km　纵向 ×'+fmt(5*soundDepthScale,1)
  if(!isLab())el('caption').textContent=flat?'平底镜面反射 · 最多 6 次':
    (profileMode===2?'左右两站分别着色':profileMode===1?'观测范围外暗显':'水层横向变化为示意')+' · '+labelText
  const key=flat?'flat'+analysis.water+'/'+soundDepthScale:g?station.id+'/'+station.cycle:'demo'
  if(key===lastBedKey&&g===reliefMap)return
  lastBedKey=key;reliefMap=g;highlightBed=-1
  if(g){
    let low=Infinity,high=-Infinity
    for(const d of g.z){
      low=Math.min(low,d);high=Math.max(high,d)
    }
    bedUniform.set([1,low,high,g.z[g.z.length>>1]])
    gl.activeTexture(gl.TEXTURE6);gl.bindTexture(gl.TEXTURE_2D,surveyTexture)
    gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MIN_FILTER,gl.NEAREST)
    gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MAG_FILTER,gl.NEAREST)
    gl.texImage2D(gl.TEXTURE_2D,0,gl.R32F,g.w,g.h,0,gl.RED,gl.FLOAT,g.z)
  }else if(flat){
    const z=analysis.water*soundDepthScale
    bedUniform.set([2,z,z,z])
  }
  else bedUniform.set([0,3100,4300,4000])
  if(!flat)bakeSurvey()
}
function configureProfiles(station,field,line){
  const second=(topic==='compare'||topic==='hydro'&&labValues.hydro.kind==='observed'&&labValues.hydro.method!=='transect')&&stations[other]!==station?stations[other]:null
  profileMode=second?2:line||topic==='overview'||topic==='ray'||mode[0]==='argo'||topic==='quality'||topic==='terrain'||['modes','oxygen','mixing'].includes(topic)&&labValues[topic]?.kind==='observed'?1:0
  const compareLegend=el('pairLabel')
  compareLegend.hidden=!second
  if(second)compareLegend.innerHTML=[station,second].map((p,i)=>'<span>'+(i?'右':'左')+' · '+(p.localCast?esc(p.name):esc(p.id)+' / '+p.cycle+(p.profile?' #'+p.profile:''))+'</span>').join('')
  if(station===lastPair[0]&&second===lastPair[1]&&field===lastPair[2])return
  lastPair=[station,second,field]
  applyField(second,station,field)
  // Two independent, metre-spaced columns use the same colour range. Missing
  // samples have a zero mask so a gap never becomes a continuous temperature.
  const bytes=new Uint8Array(12288*2*2),[lo,hi]=scene.bounds
  for(const [index,p] of [station,second].entries()){
    if(!p)continue
    const rows=p.rows
    for(let i=1;i<rows.length;i++){
      const a=rows[i-1],b=rows[i],dz=b.z-a.z
      if(dz<=0||(field==='o2'||field==='par'?b.breakBefore:dz>100||a.level+1!==b.level))continue
      for(let z=Math.max(0,Math.ceil(a.z));z<=Math.min(12287,b.z);z++){
        const k=(index*12288+z)*2,v=a[field]+(b[field]-a[field])*(z-a.z)/dz
        bytes[k]=Math.round(255*clamp((v-lo)/(hi-lo),0,1));bytes[k+1]=255
      }
    }
  }
  gl.activeTexture(gl.TEXTURE7);gl.bindTexture(gl.TEXTURE_2D,profileTexture)
  gl.texImage2D(gl.TEXTURE_2D,0,gl.RG8,4096,6,0,gl.RG,gl.UNSIGNED_BYTE,bytes)
}
function depthOnWall(side){
  if(advancedSound()&&analysis?.bed?.length)return analysis.bed[side<0?0:analysis.bed.length-1][1]
  if(!reliefMap)return bedUniform[3]/soundDepthScale
  return GeoFrame.depth(reliefMap,side*26,12.6)
}
function diagramSeries(g,p,dir){
  const along=dir==='EW',size=along?g.w:g.h,span=along?52:44.8
  return {title:along?'东西向地形断面':'南北向地形断面',depth:true,bathymetry:true,axis:dir,xUnit:'km',yUnit:'m',
    coordinates:Array.from({length:size},(_,i)=>{
      const km=(i/(size-1)-.5)*span
      return GeoFrame.position(g.lon,g.lat,along?km:0,along?0:km)
    }),
    series:[{name:along?'向东':'向北',points:Array.from({length:size},(_,i)=>[
      (i/(size-1)-.5)*span,along?g.z[(g.h>>1)*g.w+i]:g.z[(g.h-1-i)*g.w+(g.w>>1)]
    ])}]}
}
function pathTint(r){
  if(!isArrival())return r.angle===scene.angle?0:1
  return r.reflections===0?0:r.bottomHits&&r.surfaceHits?4:r.bottomHits?3:2
}
function pathName(a){
  return !isArrival()?fmt(a.angle)+'°':a.reflections===0?'直达':
     (a.surfaceHits?'海面 ×'+a.surfaceHits:'')+(a.bottomHits?' 海底 ×'+a.bottomHits:'')
}
const rayPalette=['#6ff8ff','#44a4ec','#ffc05d','#d99afb','#63e4a4']
function activeDuration(){
  return hasRay()&&scene.rays&&sample.rays.length&&level>=.57?scene.duration:12
}
function pointAtTime(ray,time){
  const {times,points}=ray
  if(!times||!times.length||time>times.at(-1)+1e-7)return null
  let l=0,r=times.length-1
  while(r-l>1){const m=(l+r)>>1;if(times[m]<time)l=m;else r=m}
  const f=clamp((time-times[l])/(times[r]-times[l]||1),0,1)
  return points[l].map((v,i)=>v+(points[r][i]-v)*f)
}
function rayChart(){
  return {trace:true,title:isArrival()?'反射路径':'声线传播',xUnit:'km',yUnit:'m',depth:true,noKey:true,
    series:sample.rays.map(a=>({name:pathName(a),color:rayPalette[pathTint(a)],points:a.points.map(([x,y])=>[x/1000,y])}))}
}
let soundDepthScale=1,soundRange=46790
function depthTick(){
  if(!advancedSound()&&soundDepthScale===1)return 1000
  const delta=850/soundDepthScale,power=10**Math.floor(Math.log10(delta))
  return [1,2,2.5,5,10].find(n=>n*power>=delta)*power
}
function configureSoundScale(){
  const h=analysis.bed?.reduce((m,p)=>Math.max(m,p[1]),0)||analysis.water
  soundDepthScale=4200/h
  soundRange=Math.max(1,analysis.range)
}
function configureSoundFloor(){
  const bed=analysis.bed
  reliefMap=null;lastBedKey='experiment';highlightBed=-1
  profileMode=topic==='coverage'||analysis.soundRows?-1:1
  if(bed?.length){
    const pixels=new Float32Array(2048)
    let i=0,low=4200
    for(let j=0;j<2048;j++){
      const x=j/2047*soundRange
      while(i<bed.length-2&&bed[i+1][0]<x)i++
      const [a,b]=bed[i],[c,d]=bed[i+1]||bed[i]
      const v=(b+(d-b)*clamp((x-a)/(c-a||1),0,1))*soundDepthScale
      low=Math.min(low,v)
      pixels[j]=v
    }
    gl.activeTexture(gl.TEXTURE6);gl.bindTexture(gl.TEXTURE_2D,surveyTexture)
    gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MIN_FILTER,gl.NEAREST)
    gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MAG_FILTER,gl.NEAREST)
    gl.texImage2D(gl.TEXTURE_2D,0,gl.R32F,2048,1,0,gl.RED,gl.FLOAT,pixels)
    bedUniform.set([3,low,4200,analysis.water*soundDepthScale])
  }else bedUniform.set([2,4200,4200,4200])
  el('scaleNote').innerHTML=(bed?'沿程海床':'假设平底 · '+fmt(analysis.water,1)+' m')+'<br>水平声程 '+fmt(soundRange/1000,3)+' km'
  el('caption').textContent='水平与垂向独立缩放 · '+(topic==='coverage'?'匀速模型':'按观测层计算声速')
}
