// Experiments contain inputs and small numerical checks, never cached results.
// The URL fragment can only select an entry in the site's verified manifest.
const Experiment=(()=>{
  const version=1,algorithm='tethys-profile-1',format='Tethys experiment'
  const maxBytes=128*1024,tag='#scene='
  const encode=text=>new TextEncoder().encode(text)
  const digest=async bytes=>Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',bytes)),x=>x.toString(16).padStart(2,'0')).join('')
  const check=(ok,why='invalid')=>{if(!ok)throw Error(why)}
  const between=(x,a,b)=>Number.isFinite(x)&&a<=x&&x<=b
  const item=(i,arr)=>Number.isInteger(i)&&i>=0&&i<arr.length
  const object=v=>v!==null&&typeof v==='object'&&!Array.isArray(v)
  let builtin,task,pending
  const labels={
    invalid:'实验文件或链接无效。请重新保存实验。',
    version:'实验版本不兼容。请用保存时的工作台版本打开。',
    resource:'实验需要其他版本的观测或数表。请使用配套版本。',
    data:'观测文件或站位已变，无法复现实验。请核对数据版本。',
    result:'复算结果与保存时不一致，已保留原实验。',
    unsupported:'当前分析包含暂不支持恢复的输入或结果。请先导出结果，或切换到剖面后保存。',
    private:'含本地文件的实验不能生成公开链接。请保存实验并保留原文件。',
    offline:'复制场景链接请使用在线版。',
    tooLong:'场景链接过长，请改用「保存实验」。',
    remote:'公开观测暂时无法载入。请联网后重试，原实验已保留。',
    mismatch:'文件内容与保存时不符，请选择原文件。',
    missing:'请再次点「打开实验」选择以下原文件，也可直接拖入。',
    notReady:'请等待计算完成，确认结果可用后再保存。',
    input:'无法复算，请核对原文件、参数和数表是否可用。',
    secure:'请使用 HTTPS、本机网址或离线单页打开工作台。'
  }
  function message(text){
    const box=el('importMsg')
    box.textContent=text
    box.scrollIntoView({block:'nearest'})
  }
  function view(){
    return {topic,field,other,depthCursor,showRays,bed:scene.bed,isolines:scene.isolines,oceanBed:scene.oceanBed,
      camera:{level,yaw,pitch,globeLat,globeYaw},playback:{pulse:scene.pulse,speed:scene.speed,playing:scene.playing},
      chartAt,chartFolded,left:!el('work').classList.contains('hideL'),right:!el('work').classList.contains('hideR')}
  }
  function validateView(v){
    check(object(v)&&modes.some(g=>g[3].includes(v.topic))&&typeof v.field==='string'&&Object.hasOwn(fields,v.field))
    const c=v.camera,p=v.playback
    // Partial zoom scales the rotation. Its unwrapped yaw can span many turns.
    check(between(c.level,0,1.9)&&between(c.yaw,-.78,.78)&&between(c.pitch,.23,1.11)&&between(c.globeLat,-1.58,1.58)&&between(c.globeYaw,-1e6,1e6))
    check(between(p.pulse,0,1)&&[.5,1,2].includes(p.speed)&&between(v.depthCursor,0,13000))
    check(Number.isInteger(v.chartAt)&&between(v.chartAt,0,256))
    for(const k of [p.playing,v.bed,v.isolines,v.showRays,v.oceanBed,v.left,v.right,v.chartFolded])check(typeof k==='boolean')
  }
  const lineTypes={drift:'ext-currents',estuary:'estuary-line',tsunami:'coast-line',surge:'coast-line'}
  function labParams(id,params,extra=[]){
    const lab=labs.find(l=>l.id===id)
    if(!lab){check(params===null);return null}
    check(object(params))
    const values={}
    for(const d of [...lab.params,...extra]){
      const x=id==='optics'&&['kind','gap','fit'].includes(d.key)&&params[d.key]===undefined?d.value:
        id==='oxygen'&&d.key==='gap'&&params.gap===undefined?60:params[d.key]
      if(d.options)check(d.options.some(([value])=>value===x))
      else if(id==='modes'&&['top','bottom'].includes(d.key))check(between(x,0,13000))
      else check(between(x,d.min,d.max)||x===d.value)
      values[d.key]=x
    }
    if(id==='hydro')for(const k of ['stationOrder','pressureBounds']){
      if(params[k]!=null){
        check(typeof params[k]==='string'&&/^[0-9.,+\s-]{0,512}$/.test(params[k]))
        values[k]=params[k]
      }
    }
    return values
  }
  function acoustics(id,p,params){
    const values=stationDefaults(p)
    const ranges={angle:[-10,10],source:[0,13000],frequency:[.1,100],receiver:[0,13000],
      aperture:[0,90],range:[1,100000],top:[0,13000],bottom:[0,13000]}
    for(const [k,[a,b]] of Object.entries(ranges)){
      check(between(params[k],a,b)||params[k]===values[k])
      values[k]=params[k]
    }
    if(['bottom','channel','coverage'].includes(id)){
      if(id!=='coverage'){
        values.soundSource=params.soundSource??'argo'
        check(['argo','file'].includes(values.soundSource))
      }
      if(id==='bottom'){
        values.bedMode=params.bedMode
        check(['file','slope'].includes(values.bedMode))
        if(importedAcousticBed)values.bedVersion=importedAcousticBed.version
      }
      if(id==='coverage')values.coverWater=params.coverWater
      for(const d of acousticControls(id,p,values)){
        if(d.options)continue
        const x=params[d.key]
        check(between(x,d.min,d.max))
        values[d.key]=x
      }
    }
    return values
  }
  function identity(p){
    return [p.id,p.cycle,p.profile,p.direction,p.mode,p.lat,p.lon,p.juld,p.rows.length,p.rows[0].z,p.rows.at(-1).z].map(v=>v??null)
  }
  // Retain unrounded checks. Ignore presentation strings and device-specific
  // worker counts. Comparisons use the same relative bound as layer verification.
  function oxygenChecks(o){
    return [o.sha256,o.accepted,o.rejected.length,o.coverage.length,o.minimum.index,
      ...['oxygen_mg_l','aou_umol_kg','saturation_pct'].map(k=>o.levels.reduce((s,r,i)=>s+(i+1)*r[k],0)),
      o.coverage.reduce((s,g)=>s+g.layers.reduce((x,l)=>x+(l.top_m??-1)+(l.bottom_m??-1),0),0)]
  }
  function controls(legacy=false){
    const p=station,a=exportData.acoustics
    const sample=rows=>[rows.length,...[0,Math.floor(rows.length/2),rows.length-1].map(i=>rows[i]?.slice(0,2))]
    // Include every level without copying the profile into the experiment.
    const columns=['level','p','z','s','t','rho','c'].map(k=>{
      let count=0,sum=0
      for(let i=0;i<p.rows.length;i++){
        const x=p.rows[i][k]
        if(Number.isFinite(x)){count++;sum+=(i+1)*x}
      }
      return [count,sum]
    })
    const coarse=legacy&&nearbyTerrain.has(p)
    const charts=exportData.charts.filter(c=>!coarse||!c.bathymetry)
      .map(c=>c.series.filter(s=>!legacy||!s.localBed).map(s=>sample(s.points)))
    // Recompute the previous latitude transect before showing the new axes.
    if(coarse&&topic==='terrain')charts.push([sample(latitudeHeights(p))])
    return {mld:p.mld_m,heat:p.heat_j_m2,levels:p.rows.length,checked:currentData.check.checked,
      columns,studyRows:topic==='study'?jobOutput?.rows.length:undefined,
      light:exportData.lightProfile?lightLab.checks(exportData.lightProfile):undefined,
      oxygen:exportData.oxygenProfile&&result?.anchor&&topic==='oxygen'?oxygenChecks(exportData.oxygenProfile):undefined,
      pigment:result?.peak&&result.joint?[result.peak.index,result.peak.mg_m3,result.peak.integral_mg_m2,
        result.peak.oxygen_mg_l,result.peak.error_mg_m3,exportData.oxygenProfile.chlorophyll.accepted]:undefined,
      cycles:exportData.oxygenCycles?[oxygenChecks(exportData.oxygenCycles.earlier),
        oxygenChecks(exportData.oxygenCycles.later),exportData.oxygenCycles.comparison.common_m,
        exportData.oxygenCycles.comparison.mean_delta_mg_l]:undefined,
      clines:topic==='oxygen'&&result?.peaks?result.peaks.map(({peak:p})=>p&&
        [p.upper_index,p.lower_index,p.mid_m,p.gradient,p.minimum_offset_m,p.oxygen_mg_l,p.hypoxic]):undefined,
      regional:result?.regional?Regional.checks():undefined,
      propagation:result?.propagation?OceanPath.checks():undefined,
      line:result?.transect?[jobOutput.origins,result.transect.total,result.transect.front,
        result.transect.sites.map(s=>[s.wmo,s.cycle,s.distance_km,s.levels.filter(l=>l.ct_c!=null).length])]:undefined,
      water:coarse?undefined:exportData.terrainModel?.centerDepthM,raw:a?.raw,charts}
  }
  function consistent(a,b){
    if(Number.isFinite(a))return Number.isFinite(b)&&Math.abs(a-b)<=1e-10*Math.max(1,Math.abs(a),Math.abs(b))
    if(!a||typeof a!=='object')return a===b
    return !!b&&typeof b==='object'&&Array.isArray(a)===Array.isArray(b)&&Object.keys(a).length===Object.keys(b).length&&
      Object.keys(a).every(k=>Object.hasOwn(b,k)&&consistent(a[k],b[k]))
  }
  function inputs(){
    const nearby=nearbySource?.entry.bundle
    const kind=currentData.builtin?'builtin':nearby?'nearby':currentData.localCast?'cast':'files'
    const batch=localInputs.get(currentData)||[]
    check(['builtin','nearby'].includes(kind)||batch.length,'unsupported')
    const ref=profileRef(station,currentData)
    const source={kind,index:stations.indexOf(station),identity:identity(station),second:identity(stations[other]),
      file:ref.file,sha256:ref.sha256,public_sha256:ref.public_sha256,relief_sha256:localMap(station)?.sha256,
      legacyAcoustics:legacyAcoustics.has(station)||undefined,
      query:nearbySource?.query,index_sha256:nearbySource?.index_sha256??station.origin?.index_sha256,
      index_date:nearbySource?.index_date??station.origin?.index_date}
    const {files,options}=captureDataView()
    let attachment=null
    if(topic==='optics'&&labValues.optics.kind==='par-local'){
      check(lightLab.local,'unsupported')
      attachment={kind:'par',params:labParams(topic,labValues.optics)}
      files.push(lightLab.local.file)
    }else if(topic==='oxygen'&&labValues.oxygen.kind==='bgc-local'){
      check(oxygenLab.local,'unsupported')
      attachment={kind:'oxygen',params:labParams(topic,labValues.oxygen)}
      files.push(...oxygenLab.local.files)
    }else if(labValues[topic]?.externalSource==='local'){
      if(Object.hasOwn(lineTypes,topic)){
        const file=loadOceanLine.input(topic)
        check(file,'unsupported')
        const defs=isLab().visibleParams(labValues[topic]).filter(d=>d.key.startsWith('flow'))
        attachment={kind:'line',params:labParams(topic,labValues[topic],defs)}
        files.push(file)
      }else{
        const local=externalExperiment.capture(topic,labValues[topic])
        check(local,'unsupported')
        attachment={kind:'external',params:local.params}
        files.push(...local.files)
      }
    }
    const sound=['bottom','channel'].includes(topic)&&ac.soundSource==='file'
    const bed=topic==='bottom'&&ac.bedMode==='file'
    const aux=[...(sound?[importedSound]:[]),...(bed?[importedAcousticBed]:[])]
    const extra=aux.map(x=>localInputs.get(x)?.[0])
    check(extra.every(Boolean),'unsupported')
    return {source,options,batch,attachment,files:[...batch,...extra,...files]}
  }
  async function fingerprints(files){
    const refs=[]
    for(const f of files)refs.push({name:f.name,size:f.size,sha256:await digest(await f.arrayBuffer())})
    return refs
  }
  async function save(share){
    check(currentData&&builtin&&currentResult()&&exportData&&currentData.profiles.includes(station),'notReady')
    const v=view()
    validateView(v)
    const {source,options,batch,files,attachment}=inputs()
    if(share){
      check(!files.length,'private')
      check(/^https?:$/.test(location.protocol),'offline')
    }
    const params=acoustics(topic,station,ac)
    delete params.bedVersion
    const lab=attachment?null:labParams(topic,labValues[topic]??null)
    const doc={format,version,algorithm,resources:experimentResources,source,view:v,params,lab,options,
      batchCount:batch.length,attachment,checks:controls()}
    // Freeze the state before asynchronous file reads or clipboard permission.
    const snapshot=JSON.parse(JSON.stringify(doc))
    snapshot.files=await fingerprints(files)
    const json=JSON.stringify(snapshot)
    check(encode(json).length<=maxBytes,'unsupported')
    const text=JSON.stringify({...snapshot,checksum:await digest(encode(json))})
    if(!share)return text
    // Compress only the link. The JSON and its numerical checks stay intact.
    let bytes=encode(text),prefix=''
    if(globalThis.CompressionStream&&globalThis.DecompressionStream){
      const stream=new Blob([bytes]).stream().pipeThrough(new CompressionStream('gzip'))
      const zipped=new Uint8Array(await new Response(stream).arrayBuffer())
      if(zipped.length+3<bytes.length){bytes=zipped;prefix='gz.'}
    }
    check(bytes.length<=12000,'tooLong')
    const payload=btoa(String.fromCharCode(...bytes)).replaceAll('+','-').replaceAll('/','_').replace(/=+$/,'')
    return location.origin+location.pathname+tag+prefix+payload
  }
  async function readScene(hash){
    const zipped=hash.startsWith(tag+'gz.')
    const body=hash.slice(tag.length+(zipped?3:0))
    check(body.length<=16000&&/^[a-zA-Z0-9_-]+$/.test(body))
    const bytes=Uint8Array.from(atob(body.replaceAll('-','+').replaceAll('_','/')),c=>c.charCodeAt(0))
    if(!zipped)return new TextDecoder().decode(bytes)
    check(globalThis.DecompressionStream,'version')
    // Limit decoded data before building or parsing the JSON.
    const reader=new Blob([bytes]).stream().pipeThrough(new DecompressionStream('gzip')).getReader()
    const chunks=[]
    let length=0
    for(;;){
      const {done,value}=await reader.read()
      if(done)return new Blob(chunks).text()
      length+=value.length
      if(length>maxBytes+128){await reader.cancel();throw Error('invalid')}
      chunks.push(value)
    }
  }
  async function parse(text,shared){
    const {checksum,...doc}=JSON.parse(text)
    check(doc.format===format)
    check(doc.version===version&&doc.algorithm===algorithm,'version')
    check(doc.resources===experimentResources,'resource')
    check(await digest(encode(JSON.stringify(doc)))===checksum)
    validateView(doc.view)
    const {source:s,files,batchCount:n}=doc
    check(Array.isArray(files)&&files.length<=66&&Number.isInteger(n)&&between(n,0,Math.min(32,files.length)))
    check(['builtin','nearby','cast','files'].includes(s.kind)&&(['cast','files'].includes(s.kind)===(n>0)))
    if(shared)check(!files.length,'private')
    for(const f of files)check(typeof f.name==='string'&&f.name.length<=512&&Number.isInteger(f.size)&&between(f.size,1,67108864)&&typeof f.sha256==='string'&&/^[a-f0-9]{64}$/.test(f.sha256))
    if(s.query)check(between(s.query.lat,-90,90)&&between(s.query.lon,-180,180)&&between(s.query.radiusKm,0,1000))
    if(doc.attachment)check(!shared&&files.length>n&&doc.lab===null)
    else{
      doc.lab=labParams(doc.view.topic,doc.lab)
      check(doc.lab?.externalSource!=='local'&&doc.lab?.kind!=='bgc-local'&&doc.lab?.kind!=='par-local')
    }
    return doc
  }
  async function matchFiles(refs,files){
    check(files.length<=66&&files.reduce((n,f)=>n+f.size,0)<=160*1024*1024)
    check(files.length<=refs.length,'mismatch')
    const available=[...files],ordered=[],hashes=new Map()
    for(const ref of refs){
      const candidates=available.filter(f=>f.name===ref.name)
      check(candidates.length,'missing')
      let match
      for(const f of candidates){
        if(f.size!==ref.size)continue
        if(!hashes.has(f))hashes.set(f,await digest(await f.arrayBuffer()))
        if(hashes.get(f)===ref.sha256){match=f;break}
      }
      check(match,'mismatch')
      available.splice(available.indexOf(match),1)
      ordered.push(match)
    }
    return ordered
  }
  async function prepare(doc,files,signal){
    const {source:s,view:v,params,batchCount:n}=doc
    const batch=files.slice(0,n)
    let data=builtin,input,entry
    if(s.kind==='nearby'){
      check(castKey,'remote')
      try{
        const list=await listCasts({controller:{signal}})
        entry=list.casts.find(c=>c.file===s.file&&c.sha256===s.sha256&&c.public_sha256===s.public_sha256)
        check(entry,'data')
        const bytes=await nearbyBytes(entry.bundle+'.bin',signal)
        signal.throwIfAborted()
        ;({data,input}=await ask('nearby',{entry,bytes}))
        registerRelief(data)
      }catch(e){throw Error(e.message==='data'?'data':'remote')}
    }else if(n){
      const csv=s.kind==='cast'
      check(batch.every(f=>f.size<=(csv?4194304:67108864))&&batch.reduce((sum,f)=>sum+f.size,0)<=(csv?33554432:67108864))
      if(csv)data=await textBatch(batch)
      else ({data,input}=await ask('files',{files:batch,preview:true}))
      localInputs.set(data,batch)
    }
    signal.throwIfAborted()
    const p=data.profiles[s.index]
    if(p&&s.relief_sha256!==undefined)check(localMap(p)?.sha256===s.relief_sha256,'data')
    if(s.kind==='nearby'&&(s.relief_sha256===undefined||s.legacyAcoustics===true))legacyAcoustics.add(p)
    check(item(s.index,data.profiles)&&item(v.other,data.profiles)&&consistent(identity(p),s.identity)&&
      consistent(identity(data.profiles[v.other]),s.second),'data')
    entry??=profileRef(p,data)
    check(entry.file===s.file&&entry.sha256===s.sha256&&entry.public_sha256===s.public_sha256,'data')
    let source=null
    if(s.query){
      const {lon,lat,radiusKm}=s.query
      const hit=radiusKm===0?{distanceKm:0}:ProfileEngine.near(lon,lat,radiusKm,[entry])[0]
      check(hit&&(radiusKm!==0||lon===entry.lon&&lat===entry.lat),'data')
      source={query:{lon,lat,radiusKm},distance_km:hit.distanceKm,entry,method:p.localCast?'local':'TEOS-10'}
      if(entry.file)source.url=originalURL(entry.file)
      if(entry.bundle){
        check(typeof s.index_sha256==='string'&&/^[a-f0-9]{64}$/.test(s.index_sha256)&&typeof s.index_date==='string'&&/^\d{8,14}$/.test(s.index_date))
        source.index_sha256=s.index_sha256;source.index_date=s.index_date
      }
    }
    if(s.kind==='nearby'){check(source);p.origin=source}
    let pos=n
    const text=async()=>{
      const f=files[pos++]
      check(f&&f.size<=4194304,'missing')
      return {file:f,text:await f.text()}
    }
    const sound=params.soundSource==='file'?await text():null
    const bed=params.bedMode==='file'?await text():null
    let more=files.slice(pos),line,external,oxygen,light
    if(doc.attachment){
      const {kind,params}=doc.attachment
      if(kind==='par'){
        check(v.topic==='optics'&&more.length===1&&params.kind==='par-local')
        light={data:await ask('par',{file:more[0]}),file:more[0]}
        doc.lab=labParams(v.topic,params)
      }else if(kind==='oxygen'){
        check(v.topic==='oxygen'&&(more.length===1||more.length===2)&&params.kind==='bgc-local')
        const reply=await ask('files',{files:more,preview:true})
        check(reply.oxygen,'data')
        oxygen={data:reply.oxygen,files:more}
        doc.lab=labParams(v.topic,params)
      }else if(kind==='line'){
        check(Object.hasOwn(lineTypes,v.topic)&&more.length===1&&params.externalSource==='local')
        line=await loadOceanLine.prepare(lineTypes[v.topic],more[0])
        doc.lab=labParams(v.topic,params,line.params?.params)
      }else{
        check(kind==='external')
        external=await externalExperiment.prepare(v.topic,params,more)
      }
      more=[]
    }
    check(['variable','series'].includes(v.topic)||!more.length)
    if(!input&&['variable','catalog','study','propagation'].includes(v.topic)&&data.builtin)input=await ask('demoInput')
    const prepared=await prepareDataView(v.topic,doc.options,more,input?.originals??[],data,p,input?.index,input?.files)
    return {data,input,source,p,sound,bed,prepared,line,external,oxygen,light}
  }
  function display(v){
    const c=v.camera,t=v.playback
    field=v.field;depthCursor=v.depthCursor;other=v.other;showRays=v.showRays
    chartAt=v.chartAt;chartFolded=v.chartFolded
    scene.bed=v.bed;scene.isolines=v.isolines;scene.pulse=t.pulse
    scene.speed=t.speed;scene.playing=t.playing&&!reduceMotion
    el('rate').textContent=t.speed+'×'
    siteLat=station.lat*Math.PI/180;siteLon=station.lon
    defaultLat=clamp(siteLat+.22,-1.52,1.52)
    globeLat=c.globeLat;globeYaw=c.globeYaw;yaw=c.yaw;pitch=c.pitch
    setLevel(c.level);targetLevel=c.level;lastMotionTime=spinLast=null
    oceanMap(v.oceanBed)
    visibility(!mobile.matches&&v.left,!mobile.matches&&v.right)
    changeTopic(v.topic,true)
    syncTimeline()
  }
  function install(doc,staged){
    const {view:v,params,checks}=doc
    const {data,input,p,source,sound,bed,prepared,line,external}=staged
    finishReveal();interruptFocus()
    if(pendingCalc){cancelAnimationFrame(pendingCalc);pendingCalc=0;calculate()}
    const former={currentData,previousBatch,nearbySource,station,stations,ac,importedSound,importedAcousticBed,
      activeTheme:{...activeTheme},lab:labValues[v.topic],quality:el('quality').textContent,view:view()}
    const undo=backupDataView()
    let undoLocal
    try{
      if(sound){setSoundRows(readLocalSound(sound.text));localInputs.set(importedSound,[sound.file])}
      if(bed){setBedText(bed.text);localInputs.set(importedAcousticBed,[bed.file])}
      if(staged.light)undoLocal=lightLab.install(staged.light.data,staged.light.file)
      if(staged.oxygen)undoLocal=oxygenLab.install(staged.oxygen.data,staged.oxygen.files,!checks?.pigment)
      ac=acoustics(v.topic,p,params)
      if(external){
        const installed=externalExperiment.apply(external)
        labValues[v.topic]=installed.values
        undoLocal=installed.undo
      }else if(doc.lab){
        // An earlier local import may have registered defaults for this lab.
        // Initialize that binding before restoring the verified built-in choice.
        const lab=labs.find(l=>l.id===v.topic),values={}
        const external=externalLab(v.topic,lab,values)
        for(const k of Object.keys(values))delete values[k]
        if(external)values.externalSource='builtin'
        labValues[v.topic]=Object.assign(values,doc.lab)
        if(line){
          undoLocal=loadOceanLine.install(v.topic,line)
          line.params?.seen.add(values)
        }
      }
      loadBatch(data,false,true)
      if(data.localCast)el('quality').textContent=data.profiles.length+' 条本地剖面'
      station=p;nearbySource=source;previousBatch=doc.source.kind==='nearby'?builtin:null
      applyDataView(v.topic,prepared)
      display(v)
      check(exportData&&chartAt===v.chartAt,'result')
      const actual=JSON.parse(JSON.stringify(controls(doc.source.relief_sha256===undefined)))
      // Older oxygen scenes predate the two gradient checks.
      if(actual.oxygen&&checks?.oxygen&&!Object.hasOwn(checks,'clines'))delete actual.clines
      check(consistent(actual,checks),'result')
      // Serialized worker messages publish this batch before any later query.
      const study=prepared?.study?.snapshot?prepared.study.rows.filter(r=>r.kind==='study'||r.kind==='section_station'):null
      ask('restoreInput',{input,nearby:!!previousBatch,study})
    }catch(error){
      ;({currentData,previousBatch,nearbySource,station,stations,ac,importedSound,importedAcousticBed,activeTheme}=former)
      undoLocal?.()
      if(doc.lab||external)labValues[v.topic]=former.lab
      el('quality').textContent=former.quality
      undo();display(former.view)
      throw error
    }
  }
  function lock(value){
    busy=value
    for(const id of ['pick','saveExperiment','openExperiment','shareExperiment','importType'])el(id).disabled=value
  }
  function reset(){
    pending=null
    el('sceneURL').hidden=true;el('sceneURL').value=''
    el('experimentPick').value=''
    if(task){task.abort();task=null;lock(false)}
  }
  async function run(action){
    if(busy)return
    const dialog=el('files')
    if(!dialog.open)dialog.showModal()
    const controller=task=new AbortController()
    lock(true)
    el('sceneURL').hidden=true
    try{
      check(crypto.subtle,'secure')
      await action(controller.signal)
    }catch(e){
      if(controller.signal.aborted)return
      const key=Object.hasOwn(labels,e.message)?e.message:'invalid'
      const retry=pending&&['missing','mismatch'].includes(key)
      if(!retry)pending=null
      message(labels[key]+(retry?'\n'+pending.files.map(f=>f.name).join(' · '):''))
    }finally{
      if(task===controller){task=null;lock(false)}
    }
  }
  function open(files,hash){
    if(!files.length&&!hash)return
    return run(async signal=>{
      message('正在核对输入并复算实验…')
      check(builtin,'notReady')
      const index=files.findIndex(f=>/^Tethys-experiment.*\.json$/i.test(f.name))
      let doc=pending
      if(hash){
        doc=await parse(await readScene(hash),true)
      }else if(!doc||index!==-1){
        const i=index>=0?index:files.findIndex(f=>/\.json$/i.test(f.name))
        check(i!==-1&&files[i].size<=maxBytes+128)
        const [file]=files.splice(i,1)
        doc=await parse(await file.text(),false)
      }
      signal.throwIfAborted()
      pending=doc
      const originals=await matchFiles(doc.files,files)
      signal.throwIfAborted()
      const staged=await prepare(doc,originals,signal).catch(e=>{
        if(Object.hasOwn(labels,e.message))throw e
        throw Error('input')
      })
      signal.throwIfAborted()
      install(doc,staged)
      pending=null
      el('files').close()
      notify('实验已恢复，复算核对通过。')
    })
  }
  function write(share){
    return run(async signal=>{
      pending=null
      message('正在整理实验…')
      const text=await save(share)
      signal.throwIfAborted()
      if(!share){
        saveBlob(new Blob([text],{type:'application/json'}),'Tethys-experiment-'+topic+'.json')
        message('实验已下载。使用本地数据时，请保留原文件。')
        return
      }
      try{
        await navigator.clipboard.writeText(text)
        if(!signal.aborted)message('场景链接已复制。')
      }catch{
        if(signal.aborted)return
        const url=el('sceneURL')
        url.value=text;url.hidden=false;url.focus();url.select()
        message('请复制下方场景链接。')
      }
    })
  }
  function bind(dialog){
    el('saveExperiment').onclick=()=>write(false)
    el('shareExperiment').onclick=()=>write(true)
    el('openExperiment').onclick=()=>el('experimentPick').click()
    el('experimentPick').onchange=e=>{
      const files=Array.from(e.target.files)
      e.target.value=''
      open(files)
    }
    dialog.addEventListener('close',reset)
    dialog.addEventListener('cancel',reset)
  }
  function ready(data){
    builtin=data
    const follow=()=>{
      if(!location.hash.startsWith(tag))return
      const hash=location.hash
      reset()
      open([],hash)
    }
    window.addEventListener('hashchange',follow)
    follow()
  }
  return {bind,ready,open,reset,waiting:()=>!!pending}
})()
