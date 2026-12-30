const formats=[['files','Argo 核心或溶解氧剖面 · NetCDF'],['par','光照与叶绿素 · NetCDF'],['variable','NetCDF 变量与单位'],['cast','温盐剖面 · CSV / TXT'],['sound-csv','声速剖面 · CSV'],['index','Argo 浮标目录 · TXT / GZ'],['cache','浮标目录缓存 · BIN'],['patch','目录更新或补丁 · JSON'],['snapshot','断面快照回放 · JSON'],['terrain-ref','海岸线与地形采样'],['bed','声学海床断面 · CSV'],['estuary-line','河口盐度断面 · CSV'],['coast-line','近岸水深断面 · CSV'],...externalFormats,['waves','波浪观测'],['wave-events','波浪事件'],['wave-spectrum','波谱'],['wind-power','风功率密度'],['wave-power','波浪能流'],['tides','潮汐预报对比'],['backtest','潮汐回测'],['constituents','分潮拟合'],['tide-selection','分潮筛选'],['enso','ONI 与 RONI'],['heat','海洋热含量'],['marine-heatwaves','海洋热浪'],['marine-extremes','极端海温'],['sst-trend','海温趋势']]
let worker,seq=0,storeTasks=new Map(),busy=false,geo,terrainJob,workerBackend='',surfaceData
let remoteTables=false,atlasReady=false,atlasRequest
let workerSource,restarting,sessionCheckpoint,catalogCheckpoint
async function ask(action,payload={}){
  if(!worker||restarting)await resumeWorker()
  if(remoteTables&&!atlasReady&&['files','snapshot','study','hydro','transect'].includes(action)){
    const original=currentData
    if(!atlasRequest){
      const msg='正在获取并校验 GSW-C 盐度数表…'
      el('backend').textContent=msg
      if(el('files').open)el('importMsg').textContent=msg
      atlasRequest=ask('atlas').then(()=>{atlasReady=true}).finally(()=>{
        el('backend').textContent='MoonBit · '+workerBackend
        if(el('importMsg').textContent===Locale.translate(msg))el('importMsg').textContent='正在本机读取并校验文件…'
        atlasRequest=null
      })
    }
    await atlasRequest
    if(currentData!==original)throw Error('观测批次已切换，请重新计算。')
  }
  return postTask(action,payload)
}
function postTask(action,payload={}){
  const id=++seq
  return new Promise((resolve,reject)=>{
    storeTasks.set(id,{resolve,reject})
    try{worker.postMessage({action,id,...payload})}
    catch(error){storeTasks.delete(id);reject(error)}
  })
}
const getFileHint=k=>({
  par:'选择一份含延时校正光合有效辐射（PAR）的 Argo SD 剖面。叶绿素可选。',
  files:'核心剖面最多 32 份，或打开一份测氧 SD 剖面。含合格叶绿素时自动配对。对比时同时选取同一浮标的两个周期。支持部分 NetCDF-4，单份字段最多 16 MiB，文件合计最多 64 MiB。',
  cast:'每份包含一条剖面。支持 Tethys 14 列 CSV 或 lon,lat|level,p_dbar,SA_g_kg,CT_C|…，最多 32 份。',
  'sound-csv':'一份 CSV，表头为 level,depth_m,speed_m_s。只读取声速、深度和原始层号。',
  variable:'CDF-1、CDF-2 最大 16 MiB。NetCDF-4 / HDF5 最大 64 MiB，可选数值变量。',
  index:'Argo 核心剖面目录支持 TXT 和 gzip，原文件和解压后均限 512 MiB。',cache:'从浮标目录导出的分块缓存。',patch:'导入对应原目录后，选择更新清单或此前导出的补丁。原文件保留。',
  snapshot:'选择一份断面快照，先载入原始观测和对应目录。',bed:'表头为 range_m,depth_m 的 CSV，距离递增，水深缺测写 NA。',
  'estuary-line':'CSV 表头为 distance_km,salinity，盐度缺测用 NA。',
  'coast-line':'CSV 表头为 distance_m,depth_m 或 range_m,depth_m，水深必须连续有效。',
  'terrain-ref':'海岸线 .shp 或本站 ETOPO1 十点采样 .json，任选一份或各一份，顺序不限。'
})[k]||externalHint(k)||seriesHint(k)
function loadBatch(data,initial=false,defer=false){
  registerRelief(data)
  if(!defer){
    dismissChoices()
    if(previousBatch&&data.localCast)ask('activate')
    previousBatch=nearbySource=null
  }
  currentData=data
  if(catalogSource==='current')indexData=catalogTrack=null
  if(!initial){++lastJob;++cfVersion;cfData=null;studyInputs={};cfSettings={file:'0',name:'TEMP_ADJUSTED',unit:'',row:0};surfaceData=null;studyFormat='results'}
  const active=station
  stations=data.profiles.length?data.profiles:ProfileEngine.profiles
  el('quality').textContent=data.profiles.length+' 条剖面　整批复核 '+data.check.checked.toLocaleString('en-US')+' 层'
  el('backend').textContent='MoonBit · '+workerBackend
  if(initial){
    station=stations.find(x=>x.id===active.id&&x.cycle===active.cycle&&(x.profile||0)===(active.profile||0))||stations[0]
    panel();calculate()
  }else{
    jobOutput=terrainJob=null
    if(defer)return
    if(data.profiles.length)chooseStation(0)
    else {chooseStation(0);notify('没有通过质控的可用剖面。三维场景保留内置站点。')}
    changeTopic(data.profiles.length?'profile':'quality')
  }
}
const localInputs=new WeakMap()
async function textBatch(files){
  const profiles=await Promise.all(files.map(async(f,i)=>{
    const text=await f.text()
    const p=text.includes('|')?readCastText(text):readLocalCast(text)
    p.name=f.name;p.mode='CSV';p.key='local/'+i
    return p
  }))
  return {localCast:true,profiles,names:files.map(f=>f.name),check:{checked:0},quality:[],deltas:[]}
}
async function openData(files,type){
  if(busy||!files.length)return
  if(files.some(f=>/^Tethys-experiment.*\.json$/i.test(f.name))||Experiment.waiting())return Experiment.open(files)
  dismissChoices();busy=true;el('pick').disabled=true
  const dialog=el('files')
  el('importMsg').textContent='正在本机读取并校验文件…'
  try{
    if(files.some(f=>!f.size))throw Error('文件为空，请选择有数据的文件。')
    if(type==='par'){
      if(files.length!==1)throw Error('请选择一份不超过 64 MiB 的光照剖面。')
      lightLab.install(await ask('par',{file:files[0]}),files[0])
      Object.assign(labValues.optics,{kind:'par-local',fit:10,gap:5})
      chartFolded=false
      changeTopic('optics')
    }else if(type==='files'){
      if(files.length>32||files.some(f=>!f.size||f.size>67108864)||files.reduce((n,f)=>n+f.size,0)>67108864)
        throw Error('最多 32 个文件，合计不超过 64 MiB。')
      const data=await ask('files',{files})
      if(data.oxygen){
        oxygenLab.install(data.oxygen,files)
        Object.assign(labValues.oxygen,{kind:'bgc-local',gap:60,threshold:2})
        chartFolded=false
        changeTopic('oxygen')
      }else{
        localInputs.set(data,files)
        loadBatch(data)
        if(data.profiles.length)notify('已载入 '+data.profiles.length+' 条剖面，复核 '+data.check.checked+' 层')
      }
    }else if(['index','cache','patch'].includes(type)){
      if(files.length!==1)throw Error('每次请选择一份目录文件。')
      const data=await ask('index',{file:files[0],kind:type})
      ++lastJob
      if(jobOutput?.args.src==='loaded')jobOutput=null
      directoryInfo={total:data.total,blocks:data.blocks,stats:data.stats,filters:{}}
      catalogSource='loaded';catalogView='list';catalogMode='results';queryValues={limit:'100'}
      setCatalogRows(data.rows,'loaded',{limit:'100'})
      changeTopic('catalog')
    }else if(type==='snapshot'){
      if(currentData?.localCast)throw Error('请先加载原始 NetCDF 文件。')
      if(files.length!==1)throw Error('请选择一份断面快照。')
      const src=studyInputs.studySrc||(directoryInfo?'loaded':'demo')
      const answer=await ask('snapshot',{src,snapshot:files[0],compare:studyKind==='compare'})
      jobOutput={...answer,args:{src,replayed:true}}
      const m=answer.rows[0]
      studyInputs={studySrc:src,depths:m.depths_m.join(','),bearing:m.bearing_deg,raySet:[m.top_m,m.bottom_m,m.angle_deg].join(','),studyLevels:m.levels?'yes':'no',fileOrder:m.stations.map(s=>currentData.names.indexOf(s.entry.file.split('/').pop())+1).join(',')}
      studyFormat='results';studyKind=answer.comparison?'compare':'catalog';changeTopic('study')
      replayedRequests.set(jobOutput,studyRequest(studyKind,studyInputs,'run'))
      notify('快照已回放，全部断面数据一致。')
    }else if(type==='terrain-ref'){
      const refs={coast:null,etopo:null}
      for(const f of files){
        const key=/\.shp$/i.test(f.name)?'coast':/\.json$/i.test(f.name)?'etopo':null
        if(!key||refs[key]||!f.size||f.size>(key==='coast'?16777216:65536))throw Error('仅支持一份 .shp（最大 16 MB）和一份 .json（最大 64 KB）。')
        refs[key]=f
      }
      terrainRefs=refs;terrainJob=null;changeTopic('terrain')
    }else if(type==='sound-csv'||type==='cast'){
      if(files.length>(type==='cast'?32:1)||files.some(f=>f.size>4194304)||files.reduce((n,f)=>n+f.size,0)>33554432)throw Error('请核对文件数量，每份不超过 4 MB，合计不超过 32 MB。')
      if(type==='cast'){
        const data=await textBatch(files)
        localInputs.set(data,files)
        loadBatch(data)
        el('quality').textContent=data.profiles.length+' 条本地剖面'
      }else{
        setSoundRows(readLocalSound(await files[0].text()))
        localInputs.set(importedSound,files)
        ac.soundSource='file';changeTopic('bottom')
      }
    }else if(type==='bed'){
      if(files.length!==1||!files[0].size||files[0].size>4194304)throw Error('请导入一份 4 MB 以内的海床剖面。')
      setBedText(await files[0].text());localInputs.set(importedAcousticBed,files);ac.bedMode='file';changeTopic('bottom')
    }else if(type==='variable'){
      if(files.length!==1||!files[0].size||files[0].size>67108864)throw Error('请选择一份 64 MiB 以内的文件。')
      variableFile=files[0];cfSettings={file:'custom',name:'',unit:'',row:0};cfData=null;changeTopic('variable')
    }else if(['estuary-line','coast-line'].includes(type)){
      if(files.length!==1)throw Error('请选择一份断面文件。')
      const id=await loadOceanLine(type,files[0])
      labValues[id].externalSource='local'
      if(type==='coast-line')labValues.surge.externalSource='local'
      changeTopic(id)
    }else if(type.startsWith('ext-')){
      const id=await loadExternal(type,files)
      if(type==='ext-currents'&&globalThis.loadOceanLine){
        await loadOceanLine(type,files[0]);labValues.drift.externalSource='local'
      }
      changeTopic(id)
    }else{
      const rows=await ask('series',{series:type,files})
      seriesOutput={rows,type,files};changeTopic('series')
    }
    el('files').close();el('importMsg').textContent='文件在当前浏览器中处理。'
    if(mobile.matches)visibility(false,true)
  }catch(e){
    el('importMsg').textContent='读取失败。'+showDataError(e)
    if(!dialog.open)notify(el('importMsg').textContent)
  }finally{busy=false;el('pick').disabled=false;el('pick').value=''}
}
// Fetch and verify the worker data while the GPU prepares terrain and shaders.
function startWorker(){
  const inline=workerSource instanceof Blob
  const url=inline?URL.createObjectURL(workerSource):workerSource
  try{worker=new Worker(url)}
  finally{if(inline)URL.revokeObjectURL(url)}
  const current=worker
  current.onmessage=({data:d})=>{
    if(worker!==current)return
    const cb=storeTasks.get(d.id);if(!cb)return
    storeTasks.delete(d.id)
    if(d.error){cb.reject(Error(d.error));return}
    if(d.session)sessionCheckpoint=d.session
    if(d.catalog)catalogCheckpoint=d.catalog
    cb.resolve(d.data)
  }
  current.onerror=current.onmessageerror=event=>{
    event.preventDefault()
    if(worker!==current)return
    current.terminate()
    worker=null;atlasReady=false
    const error=Error('数据处理已中断，请重试。')
    for(const q of storeTasks.values())q.reject(error)
    storeTasks.clear()
  }
}
function resumeWorker(){
  // Start once on the next user request. An unavailable script must not
  // trigger an unbounded sequence of restarts or silently select demo data.
  if(!restarting)restarting=(async()=>{
    startWorker()
    try{
      const data=await postTask('resume',{session:sessionCheckpoint,catalog:catalogCheckpoint})
      if(!workerBackend){
        workerBackend=data.backend
        if(!currentData)loadBatch(data,true)
        Experiment.ready(data)
      }
    }catch(e){worker?.terminate();worker=null;throw e}
  })().finally(()=>{restarting=null})
  return restarting
}
function prepareData(){
  const src=el('worker')
  remoteTables=!!src.dataset.url||src.dataset.atlas==='remote'
  workerSource=src.dataset.url||new Blob([src.textContent],{type:'text/javascript'})
  src.remove()
  try{startWorker()}catch(error){return Promise.resolve({error})}
  return postTask('init').then(data=>({data}),error=>({error}))
}
function initData(pending){
  pending.then(({data,error})=>{
    if(error){notify('本地数据引擎未就绪。'+error.message);return}
    workerBackend=data.backend
    if(!currentData)loadBatch(data,true)
    Experiment.ready(data)
  })
  const type=el('importType')
  type.innerHTML=formats.map(([k,n])=>option(k,n,k==='files')).join('')
  type.onchange=()=>{
    Experiment.reset()
    const k=type.value
    el('fileHint').textContent=getFileHint(k)
    el('pick').accept=({par:'.nc,.cdf,.nc4,.h5,.hdf5',files:'.nc,.nc4,.h5,.hdf5',variable:'.nc,.cdf,.h5,.hdf5,.nc4',index:'.txt,.gz,.csv',cache:'.bin,.cache',patch:'.json',snapshot:'.json','terrain-ref':'.shp,.json',bed:'.csv','ext-currents':'.json'})[k]||'.csv,.txt,.dat,.tsv,.json,.html,.htm'
    el('pick').multiple=!['par','index','cache','patch','snapshot','variable','bed','ext-currents','ext-levels'].includes(k)
    el('importMsg').textContent='文件在当前浏览器中处理。'
  }
  type.onchange()
  const modal=el('files')
  Experiment.bind(modal)
  modal.addEventListener('click',e=>{
    if(e.target!==modal)return
    const r=modal.getBoundingClientRect()
    if(e.clientX<r.left||e.clientX>r.right||e.clientY<r.top||e.clientY>r.bottom)modal.close()
  })
  modal.addEventListener('close',()=>{clear();el('pick').value=''})
  window.addEventListener('blur',clear)
  document.addEventListener('dragend',clear)
  el('pick').onchange=e=>openData(Array.from(e.target.files),type.value)
  document.addEventListener('dragover',e=>{
    if(!e.dataTransfer.types.includes('Files'))return
    e.preventDefault()
    if(!el('files').open)el('dragCover').style.display='grid'
    else el('drop').classList.add('over')
  })
  function clear(){el('dragCover').style.display='none';el('drop').classList.remove('over')}
  document.addEventListener('dragleave',e=>{if(!e.relatedTarget)clear()})
  document.addEventListener('drop',async e=>{
    e.preventDefault();clear()
    const files=Array.from(e.dataTransfer.files)
    if(!files.length)return
    if(!el('files').open){
      if(files.some(f=>/^Tethys-experiment.*\.json$/i.test(f.name)))return Experiment.open(files)
      const name=files[0].name
      type.value=files.length===1&&/\.(nc4|h5|hdf5|cdf)$/i.test(name)?'variable':files.every(f=>/\.(nc|nc4|h5|hdf5)$/i.test(f.name))?'files':/ar_index|\.gz$/i.test(name)?'index':/\.bin$/i.test(name)?'cache':/\.shp$/i.test(name)?'terrain-ref':/Tethys-section.*\.json$/i.test(name)?'snapshot':type.value
      if(files.length===1&&/\.(nc|nc4|h5|hdf5)$/i.test(name)){
        const header=new Uint8Array(await files[0].slice(0,8).arrayBuffer())
        if(header[0]===137&&header[1]===72&&header[2]===68&&header[3]===70)
          type.value=/^[DR]\d{5,8}_\d+D?\./i.test(name)?'files':'variable'
      }
      if(/\.(csv|txt)$/i.test(name)){
        const header=(await files[0].slice(0,300).text()).trim().split(/\r?\n/)[0]
        if(/^level,depth_m,speed_m_s$/.test(header))type.value='sound-csv'
        if(/^wmo,cycle,profile_index|^[\d.+-]+,[\d.+-]+\|/.test(header))type.value='cast'
        if(header==='distance_km,salinity')type.value='estuary-line'
        if(header==='range_m,depth_m')type.value='bed'
        if(header==='distance_m,depth_m')type.value='coast-line'
        if(header==='period_s,depth_m,height_m')type.value='waves'
      }
      type.onchange();el('files').showModal()
    }
    openData(files,type.value)
  })
}
const inp=(id,label,v='')=>'<label class="param">'+esc(label)+'<input type="text" style="margin-top:5px" id="'+id+'" value="'+esc(v)+'"></label>'
function dataControls(){
  let t=''
  if(topic==='quality')t='<div class="stack">'+btn('import','导入剖面','upload')+btn('demo','恢复内置观测组','reset')+btn('levels','查看逐层观测','profile')+'</div>'
  if(topic==='catalog')t=catalogControls()
  if(topic==='study')t=studyControls()
  if(topic==='terrain')t=terrainControls()
  if(topic==='variable')t=cfControls()
  if(topic==='series'){
    const opt=seriesOptions(seriesOutput)
    t=(opt?dataMenu('seriesGroup',opt.label,opt.items,opt.value):'')+'<div class="stack">'+btn('series','打开时序文件','file')+'</div>'
  }
  return '<section>'+heading('tune','数据处理')+t+'</section>'
}
function table(labels,rows){
  return '<section><div class="dataTable"><table><thead><tr>'+labels.map(l=>'<th>'+esc(l)+'</th>').join('')+'</tr></thead><tbody>'+rows.map(row=>'<tr>'+row.map(v=>'<td>'+esc(v)+'</td>').join('')+'</tr>').join('')+'</tbody></table></div></section>'
}
function bathy(lon,lat){
  const x=(Math.floor((lon+180)/360*4096)%4096+4096)%4096
  const y=clamp(Math.floor((90-lat)/180*2048),0,2047)
  const b=geo[y*4096+x]
  return b<160?(b-159)/.0205:((b-160)/1.14)**2
}
function latitudeHeights(p){
  return Array.from({length:101},(_,i)=>[i/10-5,bathy(p.lon+i/10-5,p.lat)])
}
function dataResults(){
  const base=currentData||{profiles:stations,names:[],quality:[],deltas:[],check:{checked:0}}
  const out={metrics:[],charts:[],extra:'',download:{}}
  const {profiles,quality,check}=base
  if(topic==='quality'&&base.localCast){
    sourceText='文本剖面不含 Argo 质量标记。导入 NetCDF 原文件可执行观测质控。'
    out.metrics=[['本地剖面',profiles.length,'条'],['本剖面层数',station.rows.length,'层']]
    out.charts=[chartDepth('t')];out.download={batch:base}
  }else if(topic==='quality'){
    sourceText='Argo 核心剖面 · 温度、盐度、压力按原始层号质控。导出包含剔除原因、原始层号和周期差。'
    out.metrics=[['文件数',base.names.length,'份'],['可选剖面',profiles.length+'/'+quality.length,'条'],['有效层',check.checked,'层'],[check.wasm?'Wasm / JS 复核':'JS 批量复核',check.checked?'完成':'—','']]
    out.charts=profiles.length?[chartDepth('t')]:[]
    if(profiles.length&&check.fields===7){
      out.metrics.push(['复核物性',check.fields,'项'],['工作线程',check.workers,'个'],['计算批次',check.chunks,'批'])
      for(const [key,title,xUnit] of [['alpha','热膨胀系数 α','10⁻⁴ K⁻¹'],['beta','盐收缩系数 β','10⁻⁴ kg/g']]){
        out.charts.push({title,depth:true,observed:true,xUnit,yUnit:'m',series:[{name:title,points:station.rows.map((p,i)=>[p[key]*1e4,p.z,i>0&&p.level!==station.rows[i-1].level+1])}]})
      }
    }
    const reasons={included:'可用',excluded_mode:'模式排除',no_eligible_data:'无合格层'}
    out.extra=table(['站 / 周期','有效层','状态'],quality.map(m=>[m.wmo+'/'+m.cycle,m.accepted+'/'+m.slots,m.status==='included'&&m.accepted<2?'不足两层':reasons[m.status]||m.status]))
    out.download={batch:base}
  }else if(topic==='terrain'){
    const p=station,g=localMap(p)
    sourceText='NOAA ETOPO1 基岩高程，全球采样网格 4096 × 2048。图为站点纬线东西各 5° 的粗略高程。近景海床为示意，不用于导航。'
    out.metrics=[['站点附近高程',fmt(bathy(p.lon,p.lat),0),'m'],['最深观测',fmt(p.rows.at(-1).z),'m'],['网格顶点',surfaceData?.vertices_m.length??'—',''],['定位核查',terrainJob?'已读取':'—','']]
    out.charts=g?[]:[{title:'纬线高程',xUnit:'相对经度 °',yUnit:'m',series:[{name:'高程',points:latitudeHeights(p)}]}]
    out.download={mesh:surfaceData??null,terrain:terrainJob??null}
    if(g){
      const z=g.z[g.z.length>>1],deepest=p.rows.at(-1).z
      sourceText='NOAA ETOPO 2022 · 15″ 融合高程模型。以站位为原点，向东、向北为正。地球远景使用 ETOPO1，网格计算使用全球降采样数据。'
      if(deepest>z)sourceText+='该站最深观测超过模型中心水深，请核对定位及地形精度。'
      out.metrics=[['中心水深',fmt(z,1),'m'],['最浅处',fmt(Math.min(...g.z),1),'m'],['最深处',fmt(Math.max(...g.z),1),'m'],['最深观测',fmt(deepest,1),'m'],...out.metrics.slice(2)]
      out.charts=[diagramSeries(g,p,'EW'),diagramSeries(g,p,'NS')]
      out.download.regional={...terrainMetadata(g,p),widthKm:52,heightKm:44.8,w:g.w,h:g.h,
        stepEastKm:52/(g.w-1),stepNorthKm:44.8/(g.h-1),depthM:Array.from(g.z),order:'north to south, west to east'}
    }
    return enhanceTerrainResult(out)
  }else if(topic==='catalog')return catalogResults(out,base)
  else if(topic==='variable')return cfResults(out)
  else if(topic==='study'){
    sourceText='按当前批次文件顺序复算。联合输出含逐层物性、声线、地心坐标和定深结果。跨海区站点仅用于演示。'
    const rows=jobOutput?.rows||[],count=k=>rows.filter(r=>r.kind===k).length
    out.metrics=[['输入文件',base.names.length,'份'],['断面站点',count('section_station'),'站'],['计算记录',rows.length,'条'],['声线投影',count('ray3d'),'条']]
    const deltas=studyKind==='batch'?base.deltas:[]
    const a=deltas.filter(r=>r.wmo===station.id)
    if(a.length)out.charts=[{title:'相邻周期温差',depth:true,xUnit:'°C',yUnit:'m',series:[...new Set(a.map(r=>r.first))].map(i=>({name:'周期 '+i+' → '+a.find(r=>r.first===i).last,points:a.filter(r=>r.first===i).map(r=>[r.ct_c,r.depth_m])}))}]
    out.download=studyKind==='batch'?{output:jobOutput,deltas}:{output:jobOutput}
    if(rows.length)out.extra=table(['记录类型','数量'],[...new Set(rows.map(r=>r.kind))].map(k=>[k,count(k)]))
    return sectionResults(out)
  }else return seriesResults(seriesOutput)
  return out
}
function toggleLayers(open){
  const button=$('[data-act=levels]')
  if(button){
    button.setAttribute('aria-expanded',open)
    button.lastChild.textContent=open?'收起逐层观测':'查看逐层观测'
  }
  if(!open)el('observationRows')?.remove()
}
async function doDataAction(action){
  const activeTopic=topic
  try{
    if(action==='index'||action==='series'){
      el('importType').value=action==='index'?'index':'waves';el('importType').onchange();el('files').showModal();return
    }
    if(action==='demo'){
      if(busy)return
      busy=true
      try{loadBatch(await ask('init'))}finally{busy=false}
      return
    }
    if(action==='levels'){
      if(el('observationRows')){toggleLayers(false);return}
      if(!currentData?.profiles.length)throw Error('该批次没有通过质控的观测层。')
      const host=el('readings')
      const rows=station.rows.slice(0,1500).map(a=>[a.level,fmt(a.z),fmt(a.t,3),fmt(a.s,3),fmt(a.c),fmt(a.rho,3),fmt(1e4*a.alpha,4),fmt(1e4*a.beta,4)])
      const div=document.createElement('div')
      div.innerHTML='<div class="row"><h3>逐层观测 · '+esc(station.id)+'</h3><button type="button" class="square" data-act="levels" aria-label="收起逐层观测">'+ico('close')+'</button></div>'+
        table(['层','深度 m','保守温度 °C','绝对盐度 g/kg','声速 m/s','原位密度 kg/m³','α ×10⁴','β ×10⁴'],rows)+(station.rows.length>1500?'<p class="hint">仅显示前 1,500 层，导出保留全部观测。</p>':'')
      div.id='observationRows'
      host.append(div);toggleLayers(true)
      host.scrollTop=host.scrollHeight
      if(mobile.matches)visibility(false,true)
      return
    }
    if(currentData?.localCast&&['run','front','terrain'].includes(action)&&
      !(action==='run'&&studyKind==='transect'&&el('surveyLine')?.value!=='custom'))throw Error('文件核验与联合分析需要原始 NetCDF 文件。')
    if(action==='search')await searchDirectory()
    else if(action==='terrain'||action==='mesh')await runTerrainTool(action)
    else if(action==='run'||action==='front')await runStudyUI(action)
    if(topic!==activeTopic)return
    calculate()
    if(mobile.matches)visibility(false,true)
  }catch(e){notify('计算未完成。'+showDataError(e))}
}
