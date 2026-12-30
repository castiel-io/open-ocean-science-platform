const stage=document.getElementById('viewport')
let stageW=stage.clientWidth,stageH=stage.clientHeight
const canvas=document.querySelector('canvas'), label=document.getElementById('label')
const message=document.getElementById('status')
const depths=[0,1000,2000,3000,4000,5000,6000].map(m=>{
  const e=document.createElement('span')
  e.className='depth'
  e.textContent=m.toLocaleString('en-US')+' m'
  stage.append(e)
  return e
})
const gl=canvas.getContext('webgl2',{powerPreference:'high-performance',alpha:false,antialias:false,depth:true,stencil:false})
const samplers=['noiseMap','earth','waves','layers','bed','shadeBed','survey','observed']
const clamp=(v,l,h)=>Math.min(h,Math.max(l,v))
function program(v,f){
  const p=gl.createProgram()
  for(const [type,src] of [[gl.VERTEX_SHADER,v],[gl.FRAGMENT_SHADER,f]]){
    const s=gl.createShader(type)
    gl.shaderSource(s,common+src);gl.compileShader(s)
    gl.attachShader(p,s);gl.deleteShader(s)
  }
  gl.linkProgram(p)
  return p
}
function ready(p){
  if(!gl.getProgramParameter(p,gl.LINK_STATUS)){
    throw Error(gl.getAttachedShaders(p).map(s=>gl.getShaderInfoLog(s)).join(' ')+gl.getProgramInfoLog(p))
  }
  gl.useProgram(p)
  const loc=n=>gl.getUniformLocation(p,n)
  samplers.forEach((n,i)=>gl.uniform1i(loc(n),i))
  gl.uniform1i(loc('regionDepth'),9)
  return {p,hasRegion:loc('hasRegion'),oceanBed:loc('oceanBed'),bedCursor:loc('bedCursor'),modeBand:loc('modeBand'),seabed:loc('seabed'),profileView:loc('profileView'),receiver:loc('receiver'),tip:loc('tip'),playhead:loc('playhead'),site:loc('site'),waveSettings:loc('waveSettings'),traceAnim:loc('traceAnim'),flags:loc('flags'),seaTime:loc('seaTime'),radius:loc('R'),dig:loc('dig'),rot:loc('rot'),offset:loc('offset'),extent:loc('extent'),shift:loc('shift'),screen:loc('screen')}
}
function texture(unit,w,h,bytes,wrap=false){
  const tex=gl.createTexture()
  gl.activeTexture(gl.TEXTURE0+unit); gl.bindTexture(gl.TEXTURE_2D,tex)
  gl.texImage2D(gl.TEXTURE_2D,0,bytes?gl.R8:gl.RGBA8,w,h,0,bytes?gl.RED:gl.RGBA,gl.UNSIGNED_BYTE,bytes)
  gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MIN_FILTER,gl.LINEAR)
  gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MAG_FILTER,gl.LINEAR)
  gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_WRAP_S,wrap?gl.REPEAT:gl.CLAMP_TO_EDGE)
  gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_WRAP_T,unit===0?gl.REPEAT:gl.CLAMP_TO_EDGE)
  return tex
}
function bake(p,unit,w,h){
  const tex=texture(unit,w,h,null)
  const fb=gl.createFramebuffer()
  gl.bindFramebuffer(gl.FRAMEBUFFER,fb)
  gl.framebufferTexture2D(gl.FRAMEBUFFER,gl.COLOR_ATTACHMENT0,gl.TEXTURE_2D,tex,0)
  if(gl.checkFramebufferStatus(gl.FRAMEBUFFER)!==gl.FRAMEBUFFER_COMPLETE)throw Error('WebGL framebuffer')
  gl.viewport(0,0,w,h);gl.useProgram(p.p);gl.drawArrays(gl.TRIANGLES,0,3)
  gl.bindFramebuffer(gl.FRAMEBUFFER,null);gl.deleteFramebuffer(fb);gl.deleteProgram(p.p)
  if(unit===2){
    gl.generateMipmap(gl.TEXTURE_2D)
    gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MIN_FILTER,gl.LINEAR_MIPMAP_LINEAR)
    // At grazing angles a pixel covers more water along the view than across it.
    const aniso=gl.getExtension('EXT_texture_filter_anisotropic')
    if(aniso){
      const limit=gl.getParameter(aniso.MAX_TEXTURE_MAX_ANISOTROPY_EXT)
      gl.texParameterf(gl.TEXTURE_2D,aniso.TEXTURE_MAX_ANISOTROPY_EXT,Math.min(2,limit))
    }
    gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_WRAP_S,gl.REPEAT)
    gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_WRAP_T,gl.REPEAT)
  }
}
function geometry(data,layout,mode,indices){
  const vao=gl.createVertexArray(),stride=layout.reduce((a,b)=>a+b)
  gl.bindVertexArray(vao)
  const buffers=[]
  function upload(type,arr){
    const buffer=gl.createBuffer();buffers.push(buffer)
    gl.bindBuffer(type,buffer);gl.bufferData(type,arr,gl.STATIC_DRAW)
  }
  upload(gl.ARRAY_BUFFER,new Float32Array(data))
  let offset=0
  layout.forEach((n,i)=>{
    gl.enableVertexAttribArray(i);gl.vertexAttribPointer(i,n,gl.FLOAT,false,stride*4,offset)
    offset+=4*n
  })
  if(indices)upload(gl.ELEMENT_ARRAY_BUFFER,indices)
  gl.bindVertexArray(null)
  const draw=()=>{
    gl.bindVertexArray(vao)
    if(indices)gl.drawElements(mode,indices.length,gl.UNSIGNED_INT,0)
    else gl.drawArrays(mode,0,data.length/stride)
  }
  draw.dispose=()=>{gl.deleteVertexArray(vao);buffers.forEach(b=>gl.deleteBuffer(b))}
  return draw
}
function grid(w,h,cut=false){
  const a=new Float32Array((w+1)*(h+1)*2),idx=new Uint32Array(h*(2*(w+1)+1))
  let j=0,k=0
  for(let y=0;y<=h;y++){
    for(let x=0;x<=w;x++){
      a[j++]=x/w;a[j++]=y/h
      if(cut&&y>=h*.375&&y<h*.875&&x>w/4&&x<w*3/4){if(x===w/4+1)idx[k++]=0xffffffff;continue}
      if(y<h){idx[k++]=y*(w+1)+x;idx[k++]=(y+1)*(w+1)+x}
    }
    if(y<h)idx[k++]=0xffffffff
  }
  return geometry(a,[2],gl.TRIANGLE_STRIP,idx.subarray(0,k))
}
function seedNoise(){
  let state=3310387
  return ()=>{state=(Math.imul(1664525,state)+1013904223)>>>0;return state/4294967296}
}
const random=seedNoise()
const scene={duration:12,receiver:1000,angle:3,limit:46790,source:1000,field:'t',bounds:[0,16.5],pulse:0,focus:-1,
  oceanBed:false,waveSpeed:1,waveHeight:1,waveLength:1,rays:true,bed:true,isolines:true,playing:true,speed:1,animateChart:false}
function temperature(){
  const p=sample.profile,[lo,hi]=scene.bounds
  if(p.length<2)return new Uint8Array(1024)
  let j=1
  return Uint8Array.from({length:1024},(_,i)=>{
    const z=i/1023*4800
    while(j<p.length-1&&p[j][0]<z)j++
    const [a,t]=p[j-1],[b,u]=p[j]
    const c=z>b?(scene.field==='t'?u*Math.exp((b-z)*.00058):u):t+(u-t)*clamp((z-a)/(b-a||1),0,1)
    return Math.round(clamp((c-lo)/(hi-lo),0,1)*255)
  })
}
function updateField(rows,field,bounds){
  scene.field=field;scene.bounds=bounds
  sample.profile=rows.map(r=>[r.z,r[field]])
  gl.activeTexture(gl.TEXTURE3)
  gl.texSubImage2D(gl.TEXTURE_2D,0,0,0,1024,1,gl.RED,gl.UNSIGNED_BYTE,temperature())
}
function updateRays(result){
  sample.rays=isArrival()?result.arrivals:result.rays
  scene.receiver=result.receiver
  scene.duration=Math.max(.05,...sample.rays.map(a=>a.times.at(-1)))
  scene.angle=result.angle
  scene.source=result.source
  scene.limit=result.range
  lines.dispose()
  lines=traces()
}
const localRadius=6371/20
function markers(){
  const a=[0,0,0,55,2]
  function at(x,d,z,size,kind){
    const r=localRadius-d,t=x/localRadius,p=z/localRadius
    a.push(r*Math.sin(t),r*Math.cos(t)*Math.cos(p)-localRadius,r*Math.cos(t)*Math.sin(p),size,kind)
  }
  at(-46.79/40,0,-.63,92,1)
  for(let i=0;i<1600;i++)at((random()*2-1)*1.29,random()*.92,random()*2.16-1.08,1+random()*2.4,.12*random())
  return geometry(a,[3,2],gl.POINTS)
}
function traces(){
  const a=[]
  for(const [index,ray] of sample.rays.entries()){
    const {points,times}=ray
    // Tessellate long, straight image-source legs. All vertices lie on the
    // curved shell and retain the solver's cumulative propagation time.
    const strip=[]
    for(let i=1;i<points.length;i++){
      const [x,z]=points[i-1],[y,d]=points[i],n=Math.max(1,Math.ceil((y-x)/250))
      for(let j=i===1?0:1;j<=n;j++){
        const f=j/n
        strip.push([x+(y-x)*f,z+(d-z)*f,times?(times[i-1]+(times[i]-times[i-1])*f)/scene.duration:(x+(y-x)*f)/46790])
      }
    }
    const type=times?pathTint(ray):1
    for(let j=0;j<strip.length;j++){
      const [s,d,t]=strip[j],[u,v]=strip[Math.min(strip.length-1,j+1)]
      const [r,z]=strip[Math.max(0,j-1)]
      const strength=type===0?1:type===1?.61:.88
      const row=[s/soundRange,d*soundDepthScale,(s+u-r)/soundRange,(d+v-z)*soundDepthScale,t,type]
      if(j===0&&index>0)a.push(...row,-1,0)
      a.push(...row,-1,strength,...row,1,strength)
      if(j===strip.length-1)a.push(...row,1,0)
    }
  }
  return geometry(a,[2,2,2,2],gl.TRIANGLE_STRIP)
}
let flight=1,radius=localRadius,dig=1,yaw=-.30,pitch=.415,zoom=1,scale=1,renderPending=0,restTimer=0
const matrix=new Float32Array(9),offset=new Float32Array(3),extent=new Float32Array(2),shift=new Float32Array(2)
let receiverPoint,routeP,trackLine,tipPoint,sitePoints,trackPath
function setTrajectory(path){
  trackLine?.dispose();trackLine=trackPath=null
  if(!path||path.length<2)return
  const e=path.map(p=>p[0]),n=path.map(p=>p[1]),minX=Math.min(...e),minY=Math.min(...n)
  const dx=Math.max(...e)-minX,dy=Math.max(...n)-minY
  const fit=Math.max(dx/2.12,dy/1.58,.00001)
  trackPath=path.map(([x,y])=>[(x-minX-dx/2)/fit,(y-minY-dy/2)/fit])
  const verts=[]
  trackPath.forEach(([x,y],i)=>{
    const [ax,ay]=trackPath[Math.max(0,i-1)],[bx,by]=trackPath[Math.min(trackPath.length-1,i+1)]
    for(const side of [-1,1])verts.push(x,y,bx-ax,by-ay,side,i/(path.length-1))
  })
  trackLine=geometry(verts,[2,2,2],gl.TRIANGLE_STRIP)
}
let skyP,fullP,globeP,lidP,waterP,floorP,rayP,dotP,sphere,wall,mesh,lines,dots
// Globe and section have different pivots. Match both views at nadir above
// the float, keeping the sphere center on the optical axis throughout orbit.
let siteLon=-133.408,siteLat=-32.436*Math.PI/180,defaultLat=siteLat+.22
let globeYaw=0,globeLat=defaultLat
let spinLast=null,earthDrag=null
function canSpin(){
  return flight<.48 && level===targetLevel && !animation && !focusFlight && !motion?.route &&
    earthDrag===null && !reduceMotion && !document.hidden
}
function turnEarth(now){
  const dt=spinLast===null?0:clamp(now-spinLast,0,100)
  spinLast=now
  // One eastward turn in four minutes, independent of wave and chart playback.
  // Only wrap at full orbit: view() scales yaw during the approach.
  globeYaw+=dt*2*Math.PI/240000
  if(flight<=.05&&globeYaw>Math.PI)globeYaw-=2*Math.PI
}
function view(){
  radius=2.05*Math.pow(localRadius/2.05,flight)
  const tilt=smooth((flight-.52)/.48)
  if(flight<=.52){
    const away=1-smooth((flight-.05)/.47)
    const lon=globeYaw*away,lat=siteLat+(globeLat-siteLat)*away
    const c=Math.cos(lon),s=Math.sin(lon),a=Math.cos(lat),b=Math.sin(lat)
    const n=Math.sin(siteLat),e=Math.cos(siteLat)
    matrix.set([c,b*s,-a*s,s*e,a*n-b*c*e,b*n+a*c*e,s*n,-a*e-b*c*n,-b*e+a*c*n])
    // camera([0,-radius,0]) == [0,0,-radius] for any longitude/latitude.
    offset.set([radius*matrix[3],radius*matrix[4],radius*(matrix[5]-1)])
  }else{
    const az=yaw*tilt,el=Math.PI*.5+(pitch-Math.PI*.5)*tilt
    const c=Math.cos(az),s=Math.sin(az),a=Math.cos(el),b=Math.sin(el)
    matrix.set([c,b*s,-a*s,0,a,b,s,-b*c,a*c])
    offset.fill(0)
  }
  const aspect=stageW/stageH
  const extra=clamp((bedUniform[2]*(bedUniform[0]===1?soundDepthScale:1)-4600)*.00025,0,1.6)*dig
  const h=Math.max(1.22+extra*.52+.50*Math.max(0,pitch-.53)*dig,(1.22+.72*tilt)/aspect)/zoom
  extent.set([h*aspect,h])
  shift.set([.04*Math.sin(yaw)*tilt,(.30+extra*.46-.27*Math.max(0,pitch-.47)*dig)*tilt])
}
let seaTime=0,lastMotionTime=null
const reduced=matchMedia('(prefers-reduced-motion: reduce)')
// Sample once on startup and on change. Polling matches from a frame callback
// can consume a preference change before Chromium dispatches the event.
let reduceMotion
function viewingBed(){return scene.oceanBed&&!(topic==='variable'&&cfData?.grid)}
function wavesMoving(){return scene.playing&&radius>5&&!reduceMotion&&(!viewingBed()||dig>0)}
function replaying(){return scene.playing&&controlsOn==='science'}
function moving(){
  return (wavesMoving()||replaying())&&!document.hidden&&!gl.isContextLost()
}
// Pausing stops both clocks. The rate and scrubber control only the replay.
function advanceMotion(now){
  if(!moving()){lastMotionTime=null;return}
  if(lastMotionTime!==null){
    const dt=clamp(now-lastMotionTime,0,80)*.001
    if(wavesMoving())seaTime+=dt*scene.waveSpeed
    if(replaying())window.advance?.(dt*scene.speed,now)
  }
  lastMotionTime=now
}
function use(u){
  gl.useProgram(u.p)
  gl.uniform1f(u.seaTime,seaTime)
  if(u.playhead)gl.uniform1f(u.playhead,scene.pulse)
  if(u.tip&&trackPath){
    const v=scene.pulse*(trackPath.length-1),i=Math.floor(v),f=v-i
    const a=trackPath[i],b=trackPath[i+1]||a
    gl.uniform2f(u.tip,a[0]+(b[0]-a[0])*f,a[1]+(b[1]-a[1])*f)
  }
  gl.uniform2f(u.site,siteLat,siteLon)
  gl.uniform2f(u.waveSettings,viewingBed()?scene.waveHeight*smooth(dig/.38):scene.waveHeight,scene.waveLength)
  gl.uniform3f(u.traceAnim,scene.cursorTime??scene.pulse,scene.source*soundDepthScale,scene.focus*soundDepthScale/4800)
  if(u.oceanBed)gl.uniform1i(u.oceanBed,viewingBed())
  if(u.hasRegion)gl.uniform1i(u.hasRegion,regionReady)
  if(u.bedCursor)gl.uniform3fv(u.bedCursor,bedCursor)
  if(u.modeBand)gl.uniform3fv(u.modeBand,modeBand)
  if(u.seabed)gl.uniform4fv(u.seabed,bedUniform)
  if(u.profileView)gl.uniform3f(u.profileView,profileMode,highlightBed,soundDepthScale)
  if(u.receiver)gl.uniform2f(u.receiver,scene.limit/soundRange,scene.receiver*soundDepthScale)
  gl.uniform2f(u.flags,scene.rays&&sample.rays.length?1:0,scene.isolines?1:0)
  gl.uniform1f(u.dig,dig)
  gl.uniform1f(u.radius,radius)
  gl.uniformMatrix3fv(u.rot,false,matrix)
  gl.uniform3fv(u.offset,offset)
  gl.uniform2fv(u.extent,extent);gl.uniform2fv(u.shift,shift)
  gl.uniform2f(u.screen,canvas.width,canvas.height)
}
function render(now=performance.now(),updateUI=true){
  const ratio=Math.min(devicePixelRatio,2.25,Math.sqrt(9e6/(stageW*stageH)))*scale
  const w=Math.round(stageW*ratio),h=Math.round(stageH*ratio)
  if(canvas.width!==w||canvas.height!==h){canvas.width=w;canvas.height=h}
  view()
  advanceMotion(now)
  gl.viewport(0,0,w,h)
  // Match the exposed edges of the section, including views without a sky pass.
  gl.clearColor(.003,.017+.030*dig,.046+.054*dig,1)
  gl.clear(gl.COLOR_BUFFER_BIT|gl.DEPTH_BUFFER_BIT)
  gl.disable(gl.DEPTH_TEST);gl.bindVertexArray(null)
  if(flight<.995||extent[1]>2.||pitch<.38){use(skyP);gl.drawArrays(gl.TRIANGLES,0,3)}
  regionReady=Region.bind(reliefMap)
  const distant=radius<=35
  if(distant){
    gl.enable(gl.BLEND);gl.blendFunc(gl.SRC_ALPHA,gl.ONE_MINUS_SRC_ALPHA)
    use(fullP)
    GeoGrid.bind(gl,fullP.p,topic==='variable'?cfData:null,cfSettings.row,radius)
    gl.drawArrays(gl.TRIANGLES,0,3)
    gl.disable(gl.BLEND)
  }else GeoGrid.hide()
  gl.enable(gl.DEPTH_TEST)
  if(dig<=.004&&!distant){use(globeP);sphere()}
  if(dig>.004){use(waterP);wall()}
  if(!distant&&dig<.39){
    use(lidP);mesh()
    gl.enable(gl.BLEND);gl.blendFunc(gl.SRC_ALPHA,gl.ONE_MINUS_SRC_ALPHA)
    gl.depthFunc(gl.LEQUAL)
  }
  if(dig>.015&&(scene.bed||topic==='terrain'||topic==='multipath'||advancedSound())){use(floorP);mesh()}
  gl.depthFunc(gl.LESS)
  gl.enable(gl.BLEND);gl.blendFunc(gl.ONE,gl.ONE);gl.depthMask(false)
  if(dig>.68&&scene.rays&&sample.rays.length){use(rayP);lines()}
  if(trackLine&&dig>.68){use(routeP);trackLine()}
  const pins=!motion?.route&&showGlobePins()
  if(pins){
    use(dotP);dots()
    if(sitePoints&&flight<.52)sitePoints()
    if(isArrival()&&scene.rays&&dig>.68)receiverPoint()
    if(trackLine&&dig>.68)tipPoint()
  }
  if(dig>.004){
    gl.blendFunc(gl.SRC_ALPHA,gl.ONE_MINUS_SRC_ALPHA)
    use(globeP);sphere()
  }
  gl.depthMask(true);gl.disable(gl.BLEND)
  drawMotion()
  if(!updateUI&&flight>=.52)return
  // Hit testing follows the visible frame, even before the first touch.
  projectSites()
  const q=1-offset[2]/6.8
  const px=((offset[0]/q+shift[0])/extent[0]+1)*stageW*.5
  const py=(1-(offset[1]/q+shift[1])/extent[1])*stageH*.5
  const visible=matrix[5]*(6.8-offset[2])-matrix[3]*offset[0]-matrix[4]*offset[1]>0
  const show=pins&&visible&&dig<=.01&&py>=55&&py<stageH-40&&px>=0&&px<=stageW-174
  if(show)label.style.transform='translate('+(px+33)+'px,'+(py-31)+'px)'
  const opacity=show?'1':'0'
  if(label.style.opacity!==opacity)label.style.opacity=opacity
  if(!updateUI&&pins===pinsVisible)return
  pinsVisible=pins
  document.body.classList.toggle('local',dig>.01)
  window.syncView?.()
  // Anchor the depth scale on the side wall at the same cross-track coordinate as the source.
  const side=yaw>0?1:-1
  const drawScale=dig>.985&&Math.abs(yaw)>.17&&pitch<.91&&stageW>700
  if(!drawScale){
    for(const e of depths)if(!e.hidden)e.hidden=true
    return
  }
  for(let i=0;i<depths.length;i++){
    const tick=i*depthTick()
    const e=depths[i],r=localRadius-.00025*tick*soundDepthScale
    const txt=tick.toLocaleString('en-US',{maximumFractionDigits:2})+' m'
    if(e.textContent!==txt)e.textContent=txt
    const x=side*r*Math.sin(1.30/localRadius)
    const z=-r*Math.cos(1.3/localRadius)*Math.sin(.63/localRadius)
    const y=r*Math.cos(1.3/localRadius)*Math.cos(.63/localRadius)-localRadius
    const [sx,sy]=projected(x,y,z)
    e.hidden=tick>depthOnWall(side)+.0001||sy<70||sy>stageH-74||sx<92||sx>stageW-92
    if(!e.hidden){
      e.className=side<0?'depth left':'depth right'
      e.style.transform='translate('+sx+'px,'+sy+'px) translate('+(side<0?'-100%':'0')+',-50%)'
    }
  }
}
let animation=0, level=1, targetLevel=1
const smooth=t=>{t=clamp(t,0,1);return t*t*(3-2*t)}
// Zoom through the approach in reverse before showing the global view.
// During the regional part a wheel changes the optics, not the depth factor.
function setLevel(l){
  level=clamp(l,0,1.90)
  if(level>=1){flight=1;dig=1;zoom=level;return}
  flight=smooth(level/.57)
  dig=smooth((level-.58)/.32)
  const k=clamp((level-.54)/.46,0,1)
  zoom=.655+.125*flight+.22*k*k*(.91+.09*k)
}
function reveal(){
  if(reduceMotion){render();document.body.dataset.settled='1';return}
  let start=0
  function tick(now){
    if(!start)start=now
    const t=(now-start)/6300
    setLevel(.52*smooth((t-.06)/.46)+.48*smooth((t-.37)/.63))
    render(now)
    if(t<1)animation=requestAnimationFrame(tick)
    else {animation=0;document.body.dataset.settled='1';schedule()}
  }
  tick(performance.now())
}
function finishReveal(){
  if(!animation)return
  cancelAnimationFrame(animation)
  animation=0;targetLevel=level
  document.body.dataset.settled='1'
  render()
  schedule()
}
// Camera input and continuous surface motion share a single animation frame.
// While the camera is still the HTML scale and labels need no updates.
let lastFrame=null,slow=0,viewDirty=false,nextWave=0
function schedule(){
  if(!animation&&!renderPending&&!document.hidden&&!gl.isContextLost()&&(viewDirty||level!==targetLevel||moving()||canSpin()))
    renderPending=requestAnimationFrame(drawFrame)
}
function drawFrame(now){
  renderPending=0
  if(document.hidden||gl.isContextLost())return
  const spinning=canSpin()
  if(!spinning)spinLast=null
  if(focusFlight)centerPicked(now)
  else if(level!==targetLevel){
    const dt=lastFrame===null||now-lastFrame>60?16.67:clamp(now-lastFrame,1,34)
    const delta=targetLevel-level
    const turn=Math.min(Math.PI,Math.hypot(globeYaw,globeLat-siteLat))
    const speed=level<.30 ? .90/(1+1.55*turn) :
      .40-.19*smooth((level-.36)/.18)+.34*smooth((level-.82)/.18)+1.1*smooth((level-1)/.3)
    const limit=speed*dt*.001
    const step=clamp(delta*(1-Math.exp(-dt/105)),-limit,limit)
    setLevel(Math.abs(delta)<.0005?targetLevel:level+step)
    viewDirty=true
  }
  if(viewDirty||now>=nextWave-1){
    if(spinning)turnEarth(now)
    if(viewDirty&&lastFrame!==null&&level===targetLevel){
      const dt=now-lastFrame
      if(dt>23&&dt<120)slow++
      else slow=Math.max(0,slow-1)
      if(slow>=3&&scale>.68){scale=Math.max(.66,scale*.81);slow=0}
    }
    // Once the distant globe is at rest, only advance the HTML chart cursor.
    if(!viewDirty&&!spinning&&radius<=5&&scene.animateChart){
      advanceMotion(now)
      drawMotion()
    }else render(now,viewDirty)
    viewDirty=false
    lastFrame=now
    const period=1000/60
    nextWave=nextWave>now-period&&nextWave<=now+1?nextWave+period:now+period
  }
  schedule()
}
function redraw(){
  viewDirty=true
  schedule()
  clearTimeout(restTimer)
  restTimer=setTimeout(()=>{
    slow=0
    if(scale!==1){scale=1;viewDirty=true;schedule()}
  },175)
}
function suspendSurface(){
  if(renderPending)cancelAnimationFrame(renderPending)
  renderPending=0
  lastFrame=lastMotionTime=spinLast=null
  nextWave=0
}
function interact(){
  let pinch=0,tap=null
  const active=new Map()
  function release(e){
    if(!active.delete(e.pointerId))return
    if(e.pointerType==='touch'||e.type!=='pointerup')clearGlobePointer()
    if(earthDrag===e.pointerId){
      earthDrag=null
      spinLast=performance.now()
      schedule()
    }
  }
  function reset(){
    targetLevel=1;setLevel(1);yaw=-.30;pitch=.415
    globeYaw=0;globeLat=defaultLat;redraw()
  }
  function distance(){
    const [a,b]=active.values()
    return Math.max(2,Math.hypot(a[0]-b[0],a[1]-b[1]))
  }
  function orbit(x,y){
    if(flight<.52){
      globeYaw+=x
      if(flight<=.05)globeYaw=Math.atan2(Math.sin(globeYaw),Math.cos(globeYaw))
      globeLat=clamp(globeLat+y,-1.56,1.56)
    }else{
      yaw=clamp(yaw+x,-.77,.77)
      pitch=clamp(pitch+y,.24,1.10)
    }
    redraw()
  }
  function magnify(f){
    // Equal and opposite wheel/pinch movements return to the same zoom.
    const x=(targetLevel<.78?(targetLevel-.78)/.56:Math.log(targetLevel/.78))+Math.log(f)
    targetLevel=clamp(x<0?.78+.56*x:.78*Math.exp(x),0,1.9)
    redraw()
  }
  canvas.onpointerdown=e=>{
    finishReveal();interruptFocus()
    trackGlobePointer(e)
    tap=!active.size&&e.button===0&&(targets.length||canSearchGlobe())?{id:e.pointerId,x:e.clientX,y:e.clientY}:null
    active.set(e.pointerId,[e.clientX,e.clientY]);canvas.setPointerCapture(e.pointerId)
    if(active.size===2)pinch=distance()
  }
  canvas.onpointermove=e=>{
    trackGlobePointer(e)
    if(!active.has(e.pointerId)){if(!active.size)hoverSite(e);return}
    if(tap){
      if(Math.hypot(e.clientX-tap.x,e.clientY-tap.y)<(e.pointerType==='touch'?8:4))return
      tap=null
    }
    const [x,y]=active.get(e.pointerId)
    active.set(e.pointerId,[e.clientX,e.clientY])
    if(active.size===2){let d=distance();magnify(d/pinch);pinch=d}
    else if(flight<.52){
      // One pixel of drag near the center moves the visible surface one pixel.
      // Longitude circles contract at high latitudes. Limit the gain at the poles.
      if(e.clientX!==x||e.clientY!==y)earthDrag=e.pointerId
      const gain=2*extent[1]/(stageH*radius)
      orbit((e.clientX-x)*gain/Math.max(.42,Math.cos(globeLat)),(e.clientY-y)*gain)
    }else orbit((e.clientX-x)/stageW*1.9,(e.clientY-y)/stageH*1.24)
  }
  canvas.onpointerenter=trackGlobePointer
  canvas.onpointerleave=clearGlobePointer
  // Keyboard focus can persist after a drag. The next pointer event takes over.
  canvas.onfocus=()=>{keyboardPins=canvas.matches(':focus-visible')}
  canvas.onblur=()=>{keyboardPins=false}
  canvas.onkeydown=()=>{keyboardPins=true}
  window.addEventListener('blur',clearGlobePointer)
  canvas.onlostpointercapture=canvas.onpointercancel=e=>{
    release(e)
    if(tap?.id===e.pointerId)tap=null
  }
  canvas.onpointerup=e=>{
    release(e)
    if(tap?.id!==e.pointerId)return
    tap=null
    const hits=hitSites(e)
    if(hits.length)pickSite(hits,e)
    else if(canSearchGlobe()){
      const rect=canvas.getBoundingClientRect()
      queueNearby(e.clientX-rect.left,e.clientY-rect.top)
    }
  }
  canvas.addEventListener('wheel',e=>{e.preventDefault();finishReveal();interruptFocus();magnify(Math.exp(-e.deltaY*(e.deltaMode ? .04 : .001)))},{passive:false})
  canvas.ondblclick=()=>{interruptFocus();reset()}
  window.onkeydown=e=>{
    if(e.target===canvas&&e.key==='Enter'&&canSearchGlobe()){
      e.preventDefault();interruptFocus();queueNearby(stageW/2,stageH/2);return
    }
    if(e.target.closest('input,select,textarea,button,dialog,a,#stationChoices')||e.ctrlKey||e.metaKey||e.altKey)return
    if(!['ArrowLeft','ArrowRight','ArrowUp','ArrowDown','Home','0','+','=','-'].includes(e.key))return
    e.preventDefault()
    finishReveal();interruptFocus()
    switch(e.key){
      case 'ArrowLeft':orbit(-.04,0);break
      case 'ArrowRight':orbit(.04,0);break
      case 'ArrowUp':orbit(0,-.035);break
      case 'ArrowDown':orbit(0,.035);break
      case 'Home':case '0':reset();break
      case '+':case '=':magnify(1.07);break
      case '-':magnify(1/1.07);break
    }
  }
  new ResizeObserver(()=>{
    stageW=Math.max(stage.clientWidth,1);stageH=Math.max(stage.clientHeight,1)
    el('stationChoices').reposition?.()
    redraw()
  }).observe(stage)
  window.onresize=redraw
  document.addEventListener('visibilitychange',()=>{
    suspendSurface()
    if(!document.hidden)redraw()
  })
  reduced.addEventListener('change',e=>{
    reduceMotion=e.matches
    if(reduceMotion)finishReveal()
    scene.playing=!reduceMotion
    window.syncPlayer?.()
    suspendSurface()
    redraw()
  })
  if(navigator.maxTouchPoints>0&&matchMedia('(pointer:coarse)').matches)document.getElementById('help').textContent='单指旋转　双指缩放'
}
async function start(){
  if(!gl)throw Error('WebGL 2 unavailable')
  const encoded=document.getElementById('earth')
  const unpacked=(async()=>{
    let stream
    if(encoded.dataset.url){
      const response=await fetch(encoded.dataset.url)
      if(!response.ok)throw Error('terrain')
      stream=response.body
    }else{
      const bytes=Uint8Array.fromBase64?Uint8Array.fromBase64(encoded.textContent):Uint8Array.from(atob(encoded.textContent),s=>s.charCodeAt(0))
      stream=new Blob([bytes]).stream()
    }
    const data=await new Response(stream.pipeThrough(new DecompressionStream('gzip'))).arrayBuffer()
    if(data.byteLength!==4096*2048)throw Error('terrain')
    return data
  })().catch(()=>null)
  encoded.remove()
  const pendingData=prepareData()
  const programs=[[quad,bakeWaves],[quad,bakeBed],[quad,bakeLighting],[quad,sky],[quad,'\n#define FULL_SPHERE\n'+globeFS],[globeVS,globeFS],[lidVS,globeFS],[waterVS,waterFS],[bedVS,bedFS],[rayVS,rayFS],[dotVS,dotFS],[routeVS,routeFS]].map(x=>program(...x))
  texture(0,256,256,Uint8Array.from({length:65536},()=>random()*256),true)
  texture(3,1024,1,temperature())
  const earthBytes=await unpacked
  if(!earthBytes)throw Error('terrain')
  geo=new Uint8Array(earthBytes)
  texture(1,4096,2048,geo,true)
  gl.generateMipmap(gl.TEXTURE_2D)
  gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MIN_FILTER,gl.LINEAR_MIPMAP_LINEAR)
  const [waveP,reliefP,lightP,...rest]=programs.map(ready)
  ;[skyP,fullP,globeP,lidP,waterP,floorP,rayP,dotP,routeP]=rest
  bake(waveP,2,1024,1024);bake(reliefP,4,2048,1024);initSceneData(lightP)
  sphere=grid(surfaceColumns,surfaceRows,true);wall=grid(768,8);mesh=grid(384,192)
  receiverPoint=geometry([0,0,0,49,5],[3,2],gl.POINTS)
  lines=traces();dots=markers();tipPoint=geometry([0,0,0,45,4],[3,2],gl.POINTS)
  scene.source=sample.rays[0]?.points[0][1]||1000
  reduceMotion=reduced.matches
  scene.playing=!reduceMotion
  reveal()
  if(gl.getError()!==gl.NO_ERROR)throw Error('WebGL draw failed')
  message.hidden=true;document.body.dataset.ready='1'
  interact()
  window.initDesk?.(pendingData)
}
canvas.addEventListener('webglcontextlost',e=>{e.preventDefault();suspendSurface();message.hidden=false;message.textContent='正在恢复图形设备…'})
canvas.addEventListener('webglcontextrestored',()=>location.reload())
function startPage(){start().catch(e=>{console.error(e.message);message.textContent=e.message==='terrain'?'地形数据未能载入，请刷新页面重试。':'无法绘制剖面，请在启用硬件加速的浏览器中重新打开。'})}
