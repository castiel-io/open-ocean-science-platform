// The offline file searches the current batch. Pages adds verified downloads
// and a separately paged directory. Never fetch either at application startup.
const castKey=el('worker').dataset.nearby
let nearbyWorker,castList,nearbyJob,nearbySerial=0,previousBatch,nearbySource
const availableSites=()=>previousBatch?[...stations,...previousBatch.profiles]:stations
let pinLoad,extraPins=[]
function loadNearbyPins(){
  if(!castKey||pinLoad||!currentData)return
  pinLoad=listCasts({controller:new AbortController()}).then(list=>{
    extraPins=list.casts.map(c=>({...c,id:c.wmo,date:stampDate(c.observed)}))
    if(markerEntries===stations){markerEntries=null;placeSites(stations);redraw()}
  }).catch(()=>{setTimeout(()=>{pinLoad=null},15000)})
}
function sitePins(){
  const base=availableSites()
  if(!(currentData?.builtin||previousBatch?.builtin))return base
  return base.concat(extraPins.filter(c=>c.file!==station.origin?.entry.file))
}
function selectPin(i){
  const entry=sitePins()[i]
  if(!entry?.bundle){flyToStation(i);return}
  dismissChoices()
  const {id,date,...profile}=entry
  const query={lon:entry.lon,lat:entry.lat,radiusKm:0}
  const job=nearbyJob={query,controller:new AbortController(),list:castList,batch:currentData}
  openNearby(job,{profile,distanceKm:0})
}
const canSearchGlobe=()=>flight<.48&&!animation&&!focusFlight&&!motion?.fixes&&!motion?.route&&
  level===targetLevel&&!!currentData&&!busy&&!(topic==='variable'&&cfData?.grid)
const originalURL=file=>'https://data-argo.ifremer.fr/dac/'+file
const stampDate=s=>s?s.slice(0,4)+'-'+s.slice(4,6)+'-'+s.slice(6,8):'—'

// Use the same camera-space sphere and inverse rotation as the globe shader.
function globePoint(x,y){
  if(!(stageW>0&&stageH>0&&x>=0&&x<=stageW&&y>=0&&y<=stageH))return null
  const px=(2*x/stageW-1)*extent[0]-shift[0],py=(1-2*y/stageH)*extent[1]-shift[1]
  const m=matrix,f=6.8
  const cx=offset[0]-radius*m[3],cy=offset[1]-radius*m[4],cz=offset[2]-radius*m[5]-f
  const a=px*px+py*py+f*f,b=px*cx+py*cy-f*cz
  const det=a*radius*radius-(py*cz+f*cy)**2-(px*cz+f*cx)**2-(px*cy-py*cx)**2
  if(det<0||b<=0)return null
  const t=(b-Math.sqrt(det))/a
  if(t<0)return null
  const u=(px*t-cx)/radius,v=(py*t-cy)/radius,w=(-f*t-cz)/radius
  return GeoFrame.geographic(siteLon,siteLat,
    m[0]*u+m[1]*v+m[2]*w,m[3]*u+m[4]*v+m[5]*w,m[6]*u+m[7]*v+m[8]*w)
}
function queueNearby(x,y){
  const point=globePoint(x,y)
  if(!point)return
  pickDelay=setTimeout(()=>{
    if(!canSearchGlobe())return
    const box=el('stationChoices')
    box.classList.add('nearby')
    const input=(key,label,value,min,max)=>'<label>'+label+'<input id="'+key+'" type="number" required step="any" min="'+min+'" max="'+max+'" value="'+value+'"></label>'
    box.innerHTML='<div class="row"><h3>附近观测</h3><button type="button" class="square" data-act="dismiss-sites" aria-label="关闭剖面列表">'+ico('close')+'</button></div>'+
      '<form id="nearForm">'+input('nearLon','经度 °',+point.lon.toFixed(5),-180,180)+
      input('nearLat','纬度 °',+point.lat.toFixed(5),-90,90)+input('nearRadius','半径 km',100,.1,1000)+
      '<button type="submit">查询</button></form><div role="status" id="nearMsg"></div>'+
      '<div id="nearScroll"><div id="nearReady"></div><div id="nearList"></div></div>'
    box.hidden=false
    const right=x+16+box.offsetWidth<stageW
    const position=()=>{
      const top=clamp(y-100,6,Math.max(6,stageH-506))
      box.style.left=clamp(right?x+16:x-box.offsetWidth-16,6,Math.max(6,stageW-box.offsetWidth-6))+'px'
      box.style.top=top+'px'
      box.style.maxHeight=(stageH-top-6)+'px'
    }
    position()
    box.reposition=position
    el('nearForm').onsubmit=e=>{e.preventDefault();searchNearby()}
    el('nearForm').oninput=()=>{
      cancelNearby()
      el('nearReady').replaceChildren();el('nearList').replaceChildren()
      el('nearMsg').textContent='修改后请重新查询。'
    }
    box.querySelector('[type=submit]').focus({preventScroll:true})
    searchNearby()
  },220)
}
function cancelNearby(){
  if(!nearbyJob)return
  nearbyJob.controller.abort()
  nearbyJob.request?.abort()
  nearbyWorker?.postMessage({cancel:true})
  clearTimeout(nearbyJob.timer)
  nearbyJob=null
}
async function nearbyBytes(name,signal){
  const r=await fetch('./nearby/'+name,{credentials:'omit',signal:AbortSignal.any([signal,AbortSignal.timeout(20000)])})
  if(!r.ok)throw Error('download')
  return r.arrayBuffer()
}
async function listCasts(job){
  if(!castList){
    const bytes=await nearbyBytes(castKey+'.json',job.controller.signal)
    const hash=Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',bytes)),b=>b.toString(16).padStart(2,'0')).join('')
    if(hash!==castKey)throw Error('list')
    castList=JSON.parse(new TextDecoder().decode(bytes))
  }
  return castList
}
function searchNearby(){
  cancelNearby()
  const query={lon:el('nearLon').valueAsNumber,lat:el('nearLat').valueAsNumber,radiusKm:el('nearRadius').valueAsNumber}
  const job=nearbyJob={id:++nearbySerial,query,controller:new AbortController(),batch:currentData}
  el('nearMsg').textContent=''
  el('nearScroll').scrollTop=0
  renderAvailable(job)
  if(!castKey){el('nearList').textContent='仅查询当前观测组。全球目录请使用在线版。';return}
  el('nearList').textContent='正在查找 Argo 目录…'
  listCasts(job).then(list=>{
    if(job!==nearbyJob)return
    job.list=list
    renderAvailable(job)
    if(job.result)renderDirectory(job)
  }).catch(()=>{
    if(job===nearbyJob)el('nearMsg').textContent='扩展剖面清单不可用，请重新查询。'
  })
  const failure=()=>{
    if(nearbyJob!==job)return
    nearbyWorker?.terminate();nearbyWorker=null
    el('nearList').textContent='全球目录不可用，请重新查询。'
  }
  try{
    nearbyWorker??=new Worker('./nearby/worker.js')
    job.timer=setTimeout(failure,45000)
    nearbyWorker.onerror=failure
    nearbyWorker.onmessage=({data})=>{
      if(nearbyJob!==job||data.id!==job.id)return
      clearTimeout(job.timer)
      if(data.error){failure();return}
      job.result=data
      renderDirectory(job)
    }
    nearbyWorker.postMessage({id:job.id,...query,limit:50})
  }catch{failure()}
}
function profileRef(p,base){
  const origin=base.origins?.find(m=>m.path.endsWith('/'+p.mode+p.id+'_'+String(p.cycle).padStart(3,'0')+(p.direction==='D'?'D':'')+'.nc'))
  return {lat:p.lat,lon:p.lon,wmo:p.id,cycle:p.cycle,direction:p.direction,mode:p.mode,
    observed:p.juld==null?null:new Date(Date.UTC(1950,0,1)+Math.round(86400*p.juld)*1000).toISOString().replace(/\D/g,'').slice(0,14),
    levels:p.rows.length,top_m:p.rows[0].z,bottom_m:p.rows.at(-1).z,
    ...(origin?{file:origin.path,sha256:origin.sha256}:{}),...p.origin?.entry}
}
function renderAvailable(job){
  const {lon,lat,radiusKm}=job.query
  const ready=(currentData?.profiles.length?availableSites():[]).map((p,i)=>({...profileRef(p,i<stations.length?currentData:previousBatch),i,p}))
  const open=new Set(ready.map(p=>p.file))
  const choices=ready.concat((job.list?.casts||[]).filter(c=>!open.has(c.file)))
  const matches=ProfileEngine.near(lon,lat,radiusKm,choices)
  matches.sort((a,b)=>a.distanceKm-b.distanceKm||Number(b.profile.observed)-Number(a.profile.observed)||
    (a.profile.file<b.profile.file?-1:a.profile.file>b.profile.file?1:0))
  job.matches=matches
  const host=el('nearReady')
  host.innerHTML=(matches.length?'<div class="nearTitle">可直接打开 · '+matches.length+'</div>':
    (job.list||!castKey?'此范围内暂无可直接打开的剖面。':''))+
    matches.map(({profile:p,distanceKm},i)=>{
      const name=p.p?.localCast?esc(p.p.name):esc(p.wmo)+' / '+esc(p.cycle)+(p.p?.profile?' #'+p.p.profile:'')
      return '<button type="button" data-near="'+i+'"><span class="row"><b>'+name+'</b><strong>'+fmt(distanceKm,2)+' km</strong></span><small>'+
        (p.file?'Argo GDAC':'本地观测')+' · '+stampDate(p.observed)+' · '+fmt(p.top_m,1)+'–'+fmt(p.bottom_m,1)+' m · '+p.levels+' 层</small></button>'
    }).join('')
  host.onclick=e=>{
    const b=e.target.closest('[data-near]')
    if(b)openNearby(job,job.matches[+b.dataset.near])
  }
}
function renderDirectory(job){
  const {rows,complete,matched,date,revision}=job.result
  const list=el('nearList')
  if(job.list&&revision!==job.list.revision){
    job.request?.abort()
    job.list=null;renderAvailable(job)
    el('nearMsg').textContent=''
    list.textContent='目录版本已变化，请刷新网页。'
    return
  }
  const direct=new Set(job.matches.map(m=>m.profile.file))
  const rest=rows.filter(r=>!direct.has(r.file))
  list.innerHTML=(complete?'':'<div class="nearWarn">部分区域未加载，计数不完整，请重新查询。</div>')+
    '<div class="nearTitle">Argo GDAC · '+stampDate(date)+' · 目录命中 '+matched+'</div>'+
    (complete&&!matched?'此范围内没有目录记录。':'')+
    (matched>rows.length?'<small>仅列出最近的 50 条，已可打开的除外。</small>':'')+
    (rest.length?'<small>仅有目录信息，深度未知。下载原始文件后可尝试导入。</small>':'')+
    rest.map(r=>'<a href="'+esc(originalURL(r.file))+'" target="_blank" rel="noopener noreferrer"><span>'+
      esc(r.wmo)+' / '+esc(r.cycle)+' · '+fmt(r.distance_km,2)+' km<small>'+stampDate(r.observed)+' · '+coords(r)+'</small></span><span>原始文件 ↗</span></a>').join('')
}
async function openNearby(job,choice){
  if(job!==nearbyJob||busy)return
  job.request?.abort()
  const request=job.request=new AbortController()
  const {profile:{i,p,...entry},distanceKm}=choice
  const status=message=>{if(el('nearMsg'))el('nearMsg').textContent=message;else notify(message)}
  const source={query:job.query,distance_km:distanceKm,entry,method:p?.localCast?'local':'TEOS-10',
    ...(entry.file?{url:originalURL(entry.file)}:{}),
    ...(entry.bundle&&job.list?{index_sha256:job.list.revision,index_date:job.list.date}:{})}
  if(p){flyToStation(i,source);canvas.focus();return}
  status('正在下载并复核剖面…')
  try{
    const bytes=await nearbyBytes(entry.bundle+'.bin',request.signal)
    if(request.signal.aborted)return
    const {data,input}=await ask('nearby',{bytes,entry})
    if(request.signal.aborted||job!==nearbyJob||currentData!==job.batch||busy||flight>=.48)return
    // Worker messages are serialized. Commit only after all checks passed.
    ask('activate',{input})
    previousBatch??=currentData
    data.profiles[0].origin=source
    loadBatch(data,false,true)
    flyToStation(0,source)
    canvas.focus()
  }catch(error){
    if(job!==nearbyJob||request.signal.aborted)return
    status(error.message==='download'||error.name==='TypeError'||error.name==='TimeoutError'?
      '下载失败，请点选剖面重试。':'剖面校验失败，已保留原观测。请重新查询。')
  }
}
