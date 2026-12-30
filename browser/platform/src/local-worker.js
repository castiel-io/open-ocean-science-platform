// All study data stays in the page's dedicated local worker.
const decode=b=>Uint8Array.fromBase64?Uint8Array.fromBase64(b):Uint8Array.from(atob(b),c=>c.charCodeAt(0))
const unpack=b=>new Response(new Blob([decode(b)]).stream().pipeThrough(new DecompressionStream('gzip'))).blob()
let localSession,localStudy,localOxygen,atlas,wasm,batch,ready,atlasTask,originalFiles
async function loadAtlas(){
  if(localSession)return
  const source=headers.remote?await remoteAtlas(headers.remote):
    {grid:await unpack(headers.grid),boundaries:await unpack(headers.boundaries)}
  const [grid,boundaries]=await verifyAtlas(source)
  if(!engine.openObservationAtlas(grid,boundaries,(profile,study,oxygen)=>{
    localOxygen=oxygen
    localSession=session(profile)
    localStudy=study
  }))throw Error('Could not read the salinity atlas.')
  atlas=source
}
async function initialize(){
  if(!headers.remote)await loadAtlas()
  try{wasm=(await WebAssembly.instantiate(decode(wasmBytes))).instance.exports}catch{}
  return wasm?'Wasm GC + JS':'JavaScript'
}
function serialBatch(input){
  const output=new Float64Array(input.length/4*7)
  for(let at=0;at<input.length;at+=4096*4){
    const n=Math.min(4096,(input.length-at)/4),offset=at/4*7
    for(const k of wasm?[wasm,bulk]:[bulk]){
      try{
        if(k.openBatch(n)!==n)throw Error('批量计算初始化失败')
        for(let i=0;i<n;i++){
          const j=at+i*4
          if(k.appendSample(input[j],input[j+1],input[j+2],input[j+3])!==i+1)throw Error('样本超出计算范围')
        }
        if(k.solveBatch()!==n)throw Error('有观测层超出物性计算范围')
        for(let i=0;i<n*7;i++){
          const v=k.fieldValue(i),prev=output[offset+i]
          if(!Number.isFinite(v))throw Error('海水物性计算结果无效')
          if(k===bulk&&wasm){
            if(Math.abs(prev-v)>1e-12*Math.max(1,Math.abs(prev),Math.abs(v)))throw Error('JS 与 Wasm 的海水物性结果不一致')
          }else output[offset+i]=v
        }
      }finally{k.closeBatch()}
    }
  }
  return output
}
// The regional archive contains GSW-C reference fields. Always recompute
// from SA, in-situ temperature, pressure and latitude in the current engine.
async function regionalRows(){
  const {data,grid,audit}=JSON.parse(await (await unpack(regionalArchive)).text())
  const input=[],rows=[]
  for(const cast of data.casts)for(const l of cast.levels)if(l){
    rows.push(l);input.push(l.s,l.t90,l.p,cast.lat)
  }
  const fields=['t','rho','sigma','c','alpha','beta','z']
  const output=serialBatch(new Float64Array(input)),errors=fields.map(()=>0)
  for(const [i,r] of rows.entries()){
    for(const [j,k] of fields.entries()){
      const y=output[7*i+j],x=r[k],err=Math.abs(x-y)
      if(!Number.isFinite(x)||!Number.isFinite(y)||err>1e-10*Math.max(1,Math.abs(x)))throw Error('批量海水物性复核未通过')
      errors[j]=Math.max(errors[j],err)
      r[k]=y
    }
  }
  if(rows.length!==audit.rows)throw Error('批量海水物性复核未通过')
  RegionalStats.prepare(data,grid)
  return {data,audit,climate:{source:grid.source,sha256:grid.sha256,years:[1991,2020]},
    check:{fields,max_abs:errors,rows:rows.length,wasm:!!wasm}}
}
async function verify(rows){
  const levels=rows.filter(r=>r.kind==='level')
  const locations=new Map(rows.filter(m=>m.kind==='profile').map(m=>[[m.wmo,m.cycle,m.profile,m.direction].join('/'),m.lat]))
  const fields=['ct_c','rho_kg_m3','sigma0_kg_m3','speed_m_s','alpha','beta','depth_m']
  let checked=0,worst=0,workers=0,chunks=0,pool
  // Non-browser hosts and restricted pages retain the same bounded checks.
  if(levels.length>1024&&typeof Worker==='function'&&typeof openOfflinePool==='function'){
    const count=Math.min(4,Math.ceil(levels.length/1024),globalThis.navigator?.hardwareConcurrency||2)
    if(count>1)try{pool=openOfflinePool(!!wasm,count)}catch{}
  }
  try{
    for(let start=0;start<levels.length;start+=65536){
      const n=Math.min(65536,levels.length-start),input=new Float64Array(4*n)
      for(let i=0;i<n;i++){
        const r=levels[start+i],j=i*4
        input[j]=r.sa_g_kg;input[j+1]=r.t90_c;input[j+2]=r.p_dbar
        input[j+3]=locations.get([r.wmo,r.cycle,r.profile,r.direction].join('/'))
      }
      let values
      if(pool){
        try{values=await pool.evaluate(input)}catch(error){
          // Only startup failures can use the fallback. Never retry a rejected sample.
          if(pool.stats().dispatchedChunks)throw error
          await pool.close();pool=null
        }
      }
      if(!values){values=serialBatch(input);chunks+=Math.ceil(n/4096)}
      for(let i=0;i<n;i++){
        const r=levels[start+i],j=7*i
        for(let f=0;f<7;f++){
          if(f===4||f===5)continue
          const expected=r[fields[f]]
          const error=Math.abs(values[j+f]-expected)/Math.max(1,Math.abs(expected))
          if(!Number.isFinite(error)||error>1e-10)throw Error('批量海水物性复核未通过')
          worst=Math.max(worst,error)
        }
        r.alpha=values[j+4];r.beta=values[j+5]
        checked++
      }
    }
    if(pool){const stats=pool.stats();workers=stats.startedWorkers;chunks=stats.dispatchedChunks}
  }finally{if(pool)await pool.close()}
  return {checked,worst,wasm:!!wasm,fields:7,parallel:workers>1,workers,chunks}
}
let previousInput,demoInput
async function analyzeData(files,prepared,originalsIn=files,entry=null,preview=false){
  const result=entry?prepared:prepared?JSON.parse(await (await unpack(prepared)).text()):await localSession.analyze({files,levels:true,compare:true,depths:[10,50,100,200,500,700,1000,1500,2000]})
  const check=await verify(result)
  const profiles=[],lookup=new Map(),quality=[],deltas=[]
  for(const r of result){
    const key=[r.wmo,r.cycle,r.profile,r.direction].join('/')
    if(r.kind==='profile'){
      const m={...r,rows:[],id:r.wmo,date:r.juld!=null?new Date(Date.UTC(1950,0,1)+86400000*r.juld).toISOString().slice(0,10):'',key}
      quality.push(r)
      lookup.set(key,m)
      if(r.accepted>=2&&r.status==='included'&&Number.isFinite(r.lat)&&Number.isFinite(r.lon))profiles.push(m)
    }else if(r.kind==='level'){
      lookup.get(key)?.rows.push({z:r.depth_m,t:r.ct_c,s:r.sa_g_kg,rho:r.rho_kg_m3,c:r.speed_m_s,p:r.p_dbar,level:r.level,sigma:r.sigma0_kg_m3,alpha:r.alpha,beta:r.beta,t90:r.t90_c,sp:r.sp})
    }else if(r.kind==='delta')deltas.push(r)
  }
  const originals=new Map(trackText.split('\n').map(line=>[line.split(',')[0].split('/').pop(),line]))
  let localIndex=false
  const lines=['file,date,latitude,longitude,ocean,profiler_type,institution,date_update']
  for(const p of profiles){
    if(p.profile||!Number.isFinite(p.juld))continue
    const stamp=new Date(Date.UTC(1950,0,1)+Math.round(86400*p.juld)*1000).toISOString().replace(/\D/g,'').slice(0,14)
    const file=p.mode+p.id+'_'+String(p.cycle).padStart(3,'0')+(p.direction==='D'?'D':'')+'.nc'
    if(entry){
      lines.push(entry.file+','+entry.observed+','+entry.lat+','+entry.lon+','+entry.ocean+','+entry.profiler_type+','+entry.institution+','+entry.updated)
      continue
    }
    const line=originals.get(file),parts=line?.split(',')
    if(parts&&Math.abs(+parts[2]-p.lat)<.00051&&Math.abs(+parts[3]-p.lon)<.00051&&parts[1]===stamp)lines.push(line)
    else localIndex=true
  }
  const index=new Blob([lines.join('\n')+'\n'])
  const data={profiles,quality,deltas,check,localIndex,names:files.map(f=>f.name),rejected:result.filter(x=>x.kind==='rejected')}
  if(entry||preview)return {data,input:{files,index,originals:originalsIn}}
  batch=files;originalFiles=originalsIn;activeFiles=index;lastStudy=previousInput=null
  return data
}
// Route by the S-profile identifier, never by an untrusted file extension.
// The MoonBit reader validates the field and schema before accepting any data.
const oxygenTag=new TextEncoder().encode('Argo synthetic profile')
function hasOxygenProfile(bytes){
  for(let at=bytes.indexOf(oxygenTag[0]);at>=0;at=bytes.indexOf(oxygenTag[0],at+1))
    if(oxygenTag.every((v,i)=>bytes[at+i]===v))return true
  return false
}
async function dispatch(d){
  if(!ready)ready=initialize()
  const backend=await ready
  switch(d.action){
    case 'nearby':{
      // Validate in isolation. Only a still-current selection may change the
      // inputs used by fileAt, batch studies, snapshots and catalog queries.
      const {bytes,entry}=d
      if(await fingerprint(bytes)!==entry.bundle)throw Error('digest')
      const blob=new Blob([bytes]).stream().pipeThrough(new DecompressionStream('gzip'))
      const {file,rows,relief}=await new Response(blob).json()
      const raw=decode(file)
      if(await fingerprint(raw)!==entry.public_sha256)throw Error('file')
      const files=[new File([raw],entry.file.split('/').pop())]
      const checked=await analyzeData(files,rows,files,entry)
      const {profiles,quality,check}=checked.data,p=profiles[0]
      if(profiles.length!==1||quality.length!==1||!matchesStation(entry,p)||p.position_qc!==1||
        p.time_qc!==1||check.checked!==entry.levels||p.accepted!==entry.levels||
        p.rows[0].z!==entry.top_m||p.rows.at(-1).z!==entry.bottom_m)throw Error('profile')
      const {w,h,lat,lon,sha256}=relief
      const rawZ=decode(relief.z),area=decode(relief.area)
      if(!(Math.abs(lat-p.lat)<1e-5&&Math.abs(lon-p.lon)<1e-5&&Number.isInteger(w)&&w>1&&w<=1025&&
        w%2===1&&h===97&&rawZ.length===w*h*4&&area.length===97*97*2&&await fingerprint(rawZ)===sha256))
        throw Error('relief')
      const view=new DataView(rawZ.buffer,rawZ.byteOffset,rawZ.length),z=new Float32Array(w*h)
      for(let i=0;i<z.length;i++){
        z[i]=view.getFloat32(i*4,true)
        if(!(z[i]>=0&&z[i]<=12000))throw Error('relief')
      }
      checked.data.relief={w,h,lat,lon,z,area,sha256,source:'NOAA ETOPO 2022',resolution:'15″'}
      return checked
    }
    case 'activate':{
      if(d.input){
        previousInput??={batch,originalFiles,activeFiles,lastStudy}
        batch=originalFiles=d.input.files;activeFiles=d.input.index;lastStudy=null
      }else if(previousInput){
        ;({batch,originalFiles,activeFiles,lastStudy}=previousInput)
        previousInput=null
      }
      return true
    }
    case 'init':{
      const data=await analyzeData(demo.files.map((b,i)=>new File([decode(b)],demo.names[i])),demo.prepared)
      demoInput={files:batch,originals:originalFiles,index:activeFiles}
      return {backend,builtin:true,origins:demo.origins,...data}
    }
    case 'resume':{
      const data=await dispatch({action:'init'})
      if(d.session)({batch,originalFiles,activeFiles,previousInput,lastStudy}=d.session)
      if(d.catalog){
        const {index,cacheFile,patch}=d.catalog
        directory={index,cacheFile}
        priorPatch=patch
      }
      return data
    }
    case 'demoInput':return demoInput
    case 'experimentSearch':return search({index:d.index,options:d.options})
    case 'restoreInput':{
      // Staging a new experiment must not replace the active study on failure.
      previousInput=d.nearby?{batch:demoInput.files,originalFiles:demoInput.originals,activeFiles:demoInput.index,lastStudy:null}:null
      const input=d.input||demoInput
      batch=input.files;originalFiles=input.originals;activeFiles=input.index
      lastStudy=d.study??null
      return true
    }
    case 'fileAt':return originalFiles[d.index||0]
    case 'hdf':{
      const bytes=new Uint8Array(await d.file.arrayBuffer())
      if(!TethysHDF.detect(bytes))throw Error('文件不含可识别的 HDF5 数据。')
      return gridVariable(bytes,d.name,d.unit)
    }
    case 'par':{
      if(!d.file?.size||d.file.size>67108864)throw Error('请选择一份不超过 64 MiB 的光照剖面。')
      const file=await TethysHDF.argo(d.file,true)
      if(file.size>16777216)throw Error('单份剖面不能超过 16 MiB。')
      const raw=engine.readPAR(new Uint8Array(await file.arrayBuffer()))
      if(!raw.startsWith('{'))throw Error('需要含有效延时校正 PAR 的单周期剖面。')
      return {...JSON.parse(raw),sha256:await fingerprint(await d.file.arrayBuffer())}
    }
    case 'files':{
      const files=[]
      let total=0
      for(const file of d.files){
        const converted=await TethysHDF.argo(file)
        total+=converted.size
        if(total>64*1024*1024)throw Error('核心数据解压后合计超过 64 MiB，请分批导入。')
        files.push(converted)
      }
      const casts=[]
      for(const [i,file] of files.entries()){
        if(file.size>16*1024*1024)throw Error('单份剖面不能超过 16 MiB。')
        const bytes=new Uint8Array(await file.arrayBuffer())
        if(!hasOxygenProfile(bytes))continue
        if(files.length>2)throw Error('请打开一份或两份溶解氧剖面。')
        const raw=localOxygen(bytes)
        if(!raw.startsWith('{'))throw Error('需要延时模式的单周期溶解氧剖面。')
        const oxygen=JSON.parse(raw)
        if(!oxygen.samples.length)throw Error('没有通过质控的测氧层。')
        oxygen.sha256=await fingerprint(await d.files[i].arrayBuffer())
        casts.push(oxygen)
      }
      if(casts.length){
        if(casts.length!==files.length)throw Error('溶解氧剖面不能与核心剖面混合导入。')
        return {oxygen:casts.length===1?casts[0]:casts}
      }
      return analyzeData(files,null,d.files,null,d.preview)
    }
    case 'index':return openDirectory(d.file,d.kind)
    case 'search':return queryCatalog(d)
    case 'cache':{
      if(d.patch){if(!priorPatch)throw Error('当前没有可保存的更新。');return priorPatch}
      const dir=selectDirectory(d.src)
      return dir.cacheFile||await buildCache(dir.index)
    }
    case 'snapshot':return snapshotRun(d)
    case 'series':return analyzeSeries({series:d.series,files:d.files,detail:true})
    case 'regional':return regionalRows()
    case 'pathInput':{
      if(!demo.pathInputs||!Object.hasOwn(demo.pathInputs,d.preset))throw Error('找不到测线文件。')
      return JSON.parse(await (await unpack(demo.pathInputs[d.preset])).text())
    }
    case 'propagate':return comparePaths(d.input)
    case 'transect':
    case 'study':{
      let files=d.stagedFiles??batch
      const line=d.action==='transect',origins=[]
      if(line){
        const source=d.preset||d.builtin?demoInput.files:files
        if(!Array.isArray(d.order)||d.order.length<2||d.order.length>32||new Set(d.order).size!==d.order.length)
          throw Error('请按顺序选择 2–32 份不同的观测文件。')
        files=await Promise.all(d.order.map(async (id,i)=>{
          if(d.preset){
            const j=demo.names.indexOf(id)
            if(j>=0){origins[i]=demo.origins[j];return source[j]}
            const item=demo.additions.find(a=>a.name===id)
            if(!item)throw Error('找不到测线文件。')
            const {path,sha256}=item
            origins[i]={path,sha256}
            return new File([await unpack(item.gzip)],id)
          }
          if(!Number.isInteger(id)||id<1||id>source.length)throw Error('文件序号超出当前批次。')
          if(source===demoInput.files)origins[i]=demo.origins[id-1]
          return source[id-1]
        }))
      }
      const {data}=await readProfiles(files),out=[]
      const err=localStudy(data,d.depths,d.ray||'10,1000,2',String(d.bearing),d.levels!==false,line,s=>out.push(JSON.parse(s)))
      if(err)throw Error(err)
      return line?{rows:out,origins}:out
    }
    case 'hydro':return analyzeHydro({files:d.stagedFiles??batch,atlas,...d.options})
    case 'terrain':{
      for(const file of batch){
        const [record]=await checkTerrain({file})
        if(record.wmo===d.wmo&&record.cycle===d.cycle&&record.direction===d.direction)return d.coast||d.etopo?await checkTerrain({file,coast:d.coast,etopo:d.etopo}):[record]
      }
      throw Error('当前站点不在已载入的观测中。')
    }
    case 'surface':return JSON.parse(engine.surfaceJSON(JSON.stringify(d.request)))
    default:throw Error('未知计算任务')
  }
}
let tasks=Promise.resolve()
self.onmessage=({data:d})=>{
  // Atlas downloads must never block catalog, time series or terrain work.
  if(d.action==='atlas'){
    if(!atlasTask)atlasTask=loadAtlas().catch(error=>{atlasTask=null;throw error})
    atlasTask.then(()=>postMessage({id:d.id,data:true}),e=>postMessage({id:d.id,error:e.message}))
    return
  }
  tasks=tasks.then(async()=>{
    try{
      const data=await dispatch(d),reply={id:d.id,data}
      // Only checkpoint successful changes. File and Blob handles stay within
      // this page. Compiled tables, parsed grids and raw arrays stay in the worker.
      if(['init','activate','restoreInput'].includes(d.action)||
        d.action==='files'&&!d.preview&&!data.oxygen||d.action==='snapshot'&&!d.stagedFiles)
        reply.session={batch,originalFiles,activeFiles,previousInput,lastStudy}
      if(d.action==='index')
        reply.catalog={index:directory.index,cacheFile:directory.cacheFile,patch:priorPatch}
      postMessage(reply)
    }
    catch(e){postMessage({id:d.id,error:String(e.message||e).slice(0,320)})}
  })
}
