// The marker shader and the pointer hit test share the same unit vectors.
// Never project the far hemisphere through the globe.
let markerEntries,markerAnchor,markerNormals=[],targets=[],focusFlight,hoverPin
let globePointer=null,keyboardPins=false,pinsVisible=true
function trackGlobePointer(e){
  keyboardPins=false
  globePointer={x:e.offsetX,y:e.offsetY}
}
function clearGlobePointer(){
  globePointer=null
  if(hoverPin)clearPin()
}
function showGlobePins(){
  if(flight>=.48||reduced.matches||keyboardPins)return true
  // The canvas also covers space outside the planet. Only reveal pins over
  // the visible sphere, using the same ray as a nearby observation query.
  return !!globePointer&&globePoint(globePointer.x,globePointer.y)!==null
}
function placeSites(entries){
  if(markerEntries===entries&&markerAnchor===station)return
  markerEntries=entries;markerAnchor=station;markerNormals=[]
  const pts=[],a=Math.cos(siteLat),b=Math.sin(siteLat)
  const normal=(p,i)=>{
    if(!Number.isFinite(p.lat)||!Number.isFinite(p.lon))return
    const lon=(p.lon-siteLon)*Math.PI/180,lat=p.lat*Math.PI/180
    const x=Math.sin(lon)*Math.cos(lat),y=Math.sin(lat),z=Math.cos(lon)*Math.cos(lat)
    const v=b*y+a*z,w=-a*y+b*z
    if(i>=0)markerNormals.push({x,v,w,i})
    if(v<1-1e-12)pts.push(x,v,w,i>=0?25:10,i>=0?3:6)
  }
  if(entries===stations)sitePins().forEach(normal)
  else if(entries){
    const shown=new Set()
    for(const p of entries){
      let matched=false
      stations.forEach((s,i)=>{
        if(s.id!==(p.id||p.wmo)||s.cycle!==p.cycle||p.direction&&s.direction!==p.direction||
           !(Math.abs(s.lat-p.lat)<.00051&&Math.abs(s.lon-p.lon)<.00051))return
        matched=true
        if(!shown.has(i)){normal(s,i);shown.add(i)}
      })
      if(!matched)normal(p,-1)
    }
    // The current station remains visible in gold even with a catalogue filter.
    const active=stations.indexOf(station)
    if(!shown.has(active))normal(station,active)
  }
  sitePoints?.dispose()
  sitePoints=pts.length?geometry(pts,[3,2],gl.POINTS):null
}
function projectSites(){
  targets.length=0
  if(flight>=.52||focusFlight||motion?.fixes)return
  for(const {x,v,w,i} of markerNormals){
    if((matrix[2]*x+matrix[5]*v+matrix[8]*w)*(6.8+radius)<=radius)continue
    const [u,y]=projected(radius*x,radius*(v-1),radius*w)
    if(u>=0&&u<=stageW&&y>=0&&y<=stageH)targets.push({x:u,y,i})
  }
  if(hoverPin){
    const pt=targets.find(t=>t.i===hoverPin.i)
    if(!pt||Math.hypot(pt.x-hoverPin.x,pt.y-hoverPin.y)>12)clearPin()
  }
}
function hitSites(e){
  if(!targets.length)return []
  const rect=canvas.getBoundingClientRect()
  const x=e.clientX-rect.left,y=e.clientY-rect.top,touch=e.pointerType==='touch'
  const radius=touch?23:13
  const hits=[]
  for(const p of targets){
    const d=Math.hypot(x-p.x,y-p.y)
    if(d<=radius)hits.push({...p,d})
  }
  hits.sort((a,b)=>a.d-b.d)
  return hits.filter(h=>h.d<=hits[0].d+(touch?13:6))
}
function clearPin(){
  canvas.style.cursor=''
  hoverPin=null
  el('stationHint').hidden=true
}
function hoverSite(e){
  if(!el('stationChoices').hidden||e.pointerType==='touch'||animation||focusFlight||level!==targetLevel)return
  const hits=hitSites(e),hit=hits[0]
  if(!hit){if(hoverPin)clearPin();return}
  if(hoverPin?.i===hit.i&&hoverPin.count===hits.length)return
  hoverPin={...hit,count:hits.length}
  const tip=el('stationHint'),s=sitePins()[hit.i]
  canvas.style.cursor='pointer'
  tip.hidden=false
  tip.textContent=stationName(s)+'　'+(s.levels??s.rows.length)+' 层'+(hits.length>1?' · 附近 '+hits.length+' 条剖面':'')
  tip.style.left=clamp(hit.x-tip.offsetWidth/2,6,Math.max(6,stageW-tip.offsetWidth-6))+'px'
  tip.style.top=(hit.y<95?hit.y+20:hit.y-tip.offsetHeight-17)+'px'
}
function flyToStation(i,source=null){
  if(!availableSites()[i]||flight>=.52)return
  const away=1-smooth((flight-.05)/.47)
  if(away<.001)return
  const oldCenter=siteLon*Math.PI/180-globeYaw*away
  const oldLat=siteLat+(globeLat-siteLat)*away
  scene.pulse=0;seaTime=0
  chooseStation(i,!['overview','profile','terrain','ts','stability','compare','ray','multipath','quality'].includes(topic),source)
  const delta=siteLon*Math.PI/180-oldCenter
  globeYaw=Math.atan2(Math.sin(delta),Math.cos(delta))/away
  globeLat=siteLat+(oldLat-siteLat)/away
  if(mobile.matches)visibility(false,false)
  el('readings').scrollTop=0
  cameraTo(1)
  if(reduced.matches){globeYaw=0;globeLat=siteLat;return}
  const span=Math.hypot(globeYaw,globeLat-siteLat)*away
  if(span>.001)focusFlight={start:performance.now(),lon:globeYaw,lat:globeLat,ms:240+Math.min(680,span*375)}
}
function centerPicked(now){
  const f=focusFlight,t=clamp((now-f.start)/f.ms,0,1)
  const k=1-smooth(t)
  globeYaw=f.lon*k;globeLat=siteLat+(f.lat-siteLat)*k
  if(t>=1)focusFlight=null
  viewDirty=true
}
let pickDelay
function dismissChoices(){
  clearTimeout(pickDelay)
  cancelNearby()
  const box=el('stationChoices')
  if(!box.hidden){box.hidden=true;box.classList.remove('nearby');box.style.maxHeight='';box.reposition=null;box.replaceChildren()}
}
function interruptFocus(){
  dismissChoices()
  if(focusFlight){focusFlight=null;targetLevel=level}
  clearPin()
}
function pickSite(hits,e){
  clearPin()
  // A second press cancels the pending single click before a double-click reset.
  if(hits.length===1){
    pickDelay=setTimeout(()=>selectPin(hits[0].i),e.pointerType==='touch'?0:200)
    return
  }
  const box=el('stationChoices'),hit=hits[0]
  box.innerHTML='<div class="row"><h3>选择剖面 · '+hits.length+' 条</h3><button type="button" class="square" data-act="dismiss-sites" aria-label="关闭剖面列表">'+ico('close')+'</button></div>'+
    hits.map(({i})=>{
      const p=sitePins()[i]
      return '<button type="button" data-pick="'+i+'">'+esc(stationName(p))+'<small>'+esc(p.date)+'　'+(p.levels??p.rows.length)+' 层 · '+fmt(p.top_m??p.rows[0].z,1)+'–'+fmt(p.bottom_m??p.rows.at(-1).z,1)+' m</small></button>'
    }).join('')
  box.hidden=false
  box.style.left=clamp(hit.x-box.offsetWidth/2,6,Math.max(6,stageW-box.offsetWidth-6))+'px'
  box.style.top=clamp(hit.y+18+box.offsetHeight<stageH?hit.y+18:hit.y-18-box.offsetHeight,6,Math.max(6,stageH-box.offsetHeight-6))+'px'
  box.querySelector('[data-pick]').focus({preventScroll:true})
}
