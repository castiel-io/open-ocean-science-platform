// Data work stays in the local worker. The current batch and an index can be
// replaced independently, so a search never silently becomes a new cast.
let catalogSource='current',catalogView='list',catalogMode='results',directoryInfo=null
let queryValues={},catalogTrack=null,studyKind='batch',studyFormat='results',studyInputs={},lastJob=0
let terrainRefs={coast:null,etopo:null},variableFile=null,cfData=null,cfSettings={name:'TEMP_ADJUSTED',unit:'',row:0},seriesGroup=''
const dataMenu=(id,label,options,value)=>'<label class="param">'+esc(label)+selectList(id,options,value,label)+'</label>'
function catalogControls(){
  const dirs=[['current','已加载剖面'],['demo','GDAC · 27 支浮标']].concat(directoryInfo?[['loaded','导入的目录']]:[])
  const formats=[['results','筛选结果 · JSON'],['cache','分块缓存 · BIN']]
  if(directoryInfo?.stats&&catalogSource==='loaded')formats.push(['patch','本次更新 · JSON'])
  return dataMenu('catSrc','目录来源',dirs,catalogSource)+dataMenu('catView','查询方式',[['list','站位筛选'],['track','重建浮标轨迹']],catalogView)+
    inp('wmo','浮标编号',queryValues.wmo||'')+
    dataMenu('direction','采样方向',[['','全部'],['A','上升'],['D','下沉']],queryValues.direction||'')+
    inp('near','经度，纬度，半径 km',queryValues.near)+inp('box','西，南，东，北',queryValues.box)+
    inp('since','起始日期 · YYYY-MM-DD',queryValues.since)+inp('until','结束日期',queryValues.until)+
    '<details><summary>更多条件</summary>'+inp('cycle','周期',queryValues.cycle)+inp('updatedFrom','更新起日',queryValues.updatedFrom)+inp('updatedTo','更新止日',queryValues.updatedTo)+
    (catalogView==='list'?inp('limit','返回上限',queryValues.limit??100):'')+'</details>'+
    '<div class="stack">'+btn('search','筛选目录')+btn('index','打开本地目录','file')+'</div>'+
    (catalogSource==='current'?'':dataMenu('catalogMode','导出内容',formats,catalogMode))
}
function readQuery(values={...queryValues}){
  for(const key of ['wmo','direction','cycle','near','box','since','until','updatedFrom','updatedTo','limit'])
    if(el(key))values[key]=el(key).value.trim()
  return values
}
function catalogOptions(values,view){
  const opts={}
  const names={since:'start',until:'end',updatedFrom:'changed-from',updatedTo:'changed-to'}
  for(const [key,value] of Object.entries(values))if(value)opts[names[key]||key]=value.replaceAll('，',',')
  if(view==='track'){
    delete opts.limit;opts.track=1
    if(!opts.wmo)throw Error('请填入一个浮标编号。')
  }
  if(opts.near&&!opts.track)opts.order='distance'
  return opts
}
function trackQuery(rows){
  const stats=rows.at(-1)
  const fixes=rows.slice(0,-1).filter(f=>f.xyz_m&&Number.isFinite(f.unwrapped_lon)&&Number.isFinite(f.entry.lat))
  catalogTrack={stats,fixes,rows}
  return [stats,...fixes.map(f=>f.entry)]
}
async function catalogRows(opts,src,data,index){
  if((data?.localCast||data?.localIndex)&&src==='current'){
    if(opts.track||opts['changed-from']||opts['changed-to']||data.localCast&&(opts.start||opts.end||opts.direction))
      throw Error('时间、方向或轨迹筛选需要原始目录。')
    const invalid=()=>{throw Error('取值范围无效')}
    const limit=opts.limit??'100'
    if(!/^\d{1,9}$/.test(limit)||+limit>100000||opts.cycle&&!/^\d{1,5}$/.test(opts.cycle))invalid()
    for(const date of [opts.start,opts.end])if(date){
      const time=Date.parse(date)
      if(!Number.isFinite(time)||new Date(time).toISOString().slice(0,10)!==date)invalid()
    }
    if(opts.start&&opts.end&&opts.end<opts.start)invalid()
    let list=data.profiles.filter(m=>(!opts.wmo||m.id===opts.wmo)&&(!opts.cycle||m.cycle===+opts.cycle)&&
      (!opts.direction||m.direction===opts.direction)&&(!opts.start||m.date>=opts.start)&&(!opts.end||m.date<=opts.end))
    if(opts.near){
      const args=csvNums(opts.near)
      if(args.length!==3||Math.abs(args[0])>180||Math.abs(args[1])>90||args[2]<0)invalid()
      list=ProfileEngine.near(...args,list)
      .map(({profile,distanceKm})=>({...profile,distance_km:distanceKm}))
      .sort((a,b)=>a.distance_km-b.distance_km||b.juld-a.juld||String(a.key).localeCompare(String(b.key)))
    }else list.sort((a,b)=>a.juld-b.juld)
    if(opts.box){
      const bounds=csvNums(opts.box),[west,south,east,north]=bounds
      if(bounds.length!==4||Math.abs(west)>180||Math.abs(east)>180||south< -90||north>90||south>north)invalid()
      list=list.filter(p=>p.lat>=south&&p.lat<=north&&(
        Math.abs(p.lon)===180&&(Math.abs(west)===180||Math.abs(east)===180)||
        (west<=east?p.lon>=west&&p.lon<=east:p.lon>=west||p.lon<=east)))
    }
    const hits=list.slice(0,+limit)
    return [{matched:list.length,scanned:data.profiles.length,returned:hits.length,
      truncated:list.length>hits.length,order:opts.order||'time'},...hits]
  }
  if(index&&src==='current')return ask('experimentSearch',{index,options:opts})
  return ask('search',{src,options:opts})
}
const catalogRequests=new WeakMap()
const invalidResults=new WeakSet(),replayedRequests=new WeakMap()
let dataJob=null
function sameFilters(a,b){
  return Object.keys(a).length===Object.keys(b).length&&Object.keys(a).every(k=>a[k]===b[k])
}
// The values in a form can differ from the request that produced the display.
// Check both downloads and experiment saves, including edits without a blur.
function currentResult(){
  if(pendingCalc||dataJob===lastJob)return false
  try{
    if(topic==='catalog'){
      const draft=readQuery()
      if(!indexData)return catalogView==='list'&&catalogSource==='current'&&
        Object.entries(draft).every(([k,v])=>v===(k==='limit'?'100':''))
      const last=catalogRequests.get(indexData)
      return !invalidResults.has(indexData)&&last?.src===catalogSource&&
        sameFilters(catalogOptions(draft,catalogView),last.opts)
    }
    if(topic==='study'&&jobOutput){
      const action=jobOutput.args.options?'front':'run'
      const args=replayedRequests.get(jobOutput)||jobOutput.args
      return !invalidResults.has(jobOutput)&&
        JSON.stringify(args)===JSON.stringify(studyRequest(studyKind,readStudy({}),action))
    }
    if(topic==='variable'){
      return !!cfData&&!cfData.error&&!!(cfData.values||cfData.kind==='signature')&&
        el('cfName')?.value.trim()===cfSettings.name&&el('cfUnit')?.value===cfSettings.unit
    }
    return true
  }catch{return false}
}
function setCatalogRows(rows,src,opts){
  catalogTrack=null
  indexData=opts.track?trackQuery(rows):rows
  if(src==='current')indexData[0].builtin=true
  const query={...queryValues}
  if(opts.track)delete query.limit
  catalogRequests.set(indexData,{src,opts:{...opts},query})
}
async function searchDirectory(){
  const key=++lastJob,src=catalogSource,view=catalogView
  if(indexData)invalidResults.add(indexData)
  queryValues=readQuery()
  const opts=catalogOptions(queryValues,view)
  dataJob=key
  let rows
  try{
    rows=await catalogRows(opts,src,currentData)
  }finally{if(dataJob===key)dataJob=null}
  if(key!==lastJob||topic!=='catalog'||src!==catalogSource||view!==catalogView)return
  if(!sameFilters(opts,catalogOptions(readQuery(),view)))throw Error('参数已更改，请重新计算。')
  setCatalogRows(rows,src,opts)
  el('toast').classList.remove('visible')
  if(src==='loaded'&&!opts.track){
    const {limit,...filters}=opts
    directoryInfo.filters=filters
  }
  const first=indexData.find(x=>Number.isFinite(x.lat)&&Number.isFinite(x.lon))
  if(first){
    globeYaw=Math.atan2(Math.sin((siteLon-first.lon)*Math.PI/180),Math.cos((siteLon-first.lon)*Math.PI/180))
    globeLat=first.lat*Math.PI/180
    cameraTo(0)
  }
  scene.pulse=0;chartAt=0
}
function catalogResults(out,base){
  if(!indexData&&catalogSource!=='current'){
    sourceText='请先筛选目录。'
    return out
  }
  const [stats,...entries]=indexData||[{matched:base.profiles.length,scanned:base.profiles.length},...base.profiles]
  const info=catalogSource==='loaded'?directoryInfo:null
  sourceText=catalogSource==='current'?'按当前批次筛选。完整轨迹可选 GDAC 目录。':catalogSource==='demo'?'Argo GDAC · 2,458 条目录记录，含 27 支浮标。':'目录只含定位信息，剖面分析需要对应的原始文件。'
  out.metrics=[['扫描记录',stats.scanned??stats.total,'条'],['符合条件',stats.matched,'条'],['当前返回',entries.length,'条']]
  if(info?.blocks)out.metrics.push(['缓存块',info.blocks,'块'])
  if(info?.stats)for(const [k,n] of [['inserted','新增'],['replaced','替换'],['removed','移除'],['unchanged','未变']])out.metrics.push([n,info.stats[k],'条'])
  out.download={stats,entries,query:catalogRequests.get(indexData)?.query||{},revision:info?.stats}
  if(catalogTrack){
    const {fixes,rows}=catalogTrack
    out.download.track=rows
    out.metrics=[['有效定位',stats.usable,'次'],['累计位移',fmt(stats.distance_km,1),'km'],['连续轨迹',stats.runs,'段'],['相邻定位',stats.links,'对']]
    sourceText='轨迹仅连接相邻且时间递增的有效周期。缺测与跳号处断开。速度为两次定位之间的平均位移速率。'
    const points=fixes.map(f=>[f.unwrapped_lon,f.entry.lat,!f.leg])
    const speed=[]
    for(let i=0;i<fixes.length;i++){
      const f=fixes[i]
      if(f.leg)speed.push([f.entry.cycle,f.leg.displacement_m_s,i>0&&!fixes[i-1].leg,i])
    }
    if(points.length)out.charts=[{title:'浮标轨迹 · '+fixes[0].entry.wmo,xy:true,geoTrack:true,xUnit:'经度 °',yUnit:'纬度 °',series:[{name:'定位',points}]}]
    if(speed.length)out.charts.push({title:'周期平均位移速率',geoSpeed:true,xUnit:'周期',yUnit:'m/s',series:[{name:'位移速率',points:speed}]})
  }
  const byDistance=entries.some(p=>Number.isFinite(p.distance_km))
  out.extra=table(['浮标编号','周期','纬度','经度',...(byDistance?['距离 km']:[])],
    entries.slice(0,300).map(p=>[p.wmo||p.id,p.cycle,fmt(p.lat),fmt(p.lon),...(byDistance?[fmt(p.distance_km,3)]:[])]))
  if(entries.length>300)sourceText+=' 表内显示前 300 条，完整结果可导出。'
  return out
}
function studyControls(){
  const line=studyKind==='transect',replay=studyKind!=='batch'&&!line
  const src=directoryInfo?[['demo','GDAC 内置目录'],['loaded','导入的目录']]:[['demo','GDAC 内置目录']]
  const fields=inp('depths','断面深度 · m',studyInputs.depths??'10,50,200,700')+inp('bearing','方位角 · °',studyInputs.bearing??'42')+
    inp('raySet','声线上界 m，下界 m，角度 °',studyInputs.raySet??'10,1000,2')+
    dataMenu('studyLevels','输出逐层物性',[['yes','保留'],['no','省略']],studyInputs.studyLevels||'yes')
  return dataMenu('studyKind','复算方式',[['batch','当前批次'],['transect','多站断面'],['catalog','目录核验与快照'],['compare','与上次核验断面对比']],studyKind)+
    (line?Transect.controls(studyInputs):'')+
    (replay?dataMenu('studySrc','核验目录',src,studyInputs.studySrc||'demo')+
    inp('fileOrder','文件序号 · 按测线顺序',studyInputs.fileOrder??(currentData?.builtin?'2,10':'1,2'))+
    '<details><summary>当前文件顺序</summary><div class="hint">'+(currentData?.names||[]).map((name,i)=>esc((i+1)+'　'+name)).join('<br>')+'</div></details>':'')+
    fields+(replay||line?'':inp('threshold','温度锋阈值 · °C/km',studyInputs.threshold??'0.005'))+
    '<div class="stack">'+btn('run','联合复算','layers')+(replay||line?'':btn('front','水文断面与锋面'))+'</div>'+
    (jobOutput?.snapshot?dataMenu('studyFormat','导出内容',[['results','完整结果'],['snapshot','可回放的断面快照']],studyFormat):'')
}
function readStudy(values=studyInputs){
  for(const key of ['depths','bearing','raySet','fileOrder','threshold','studySrc','studyLevels','surveyLine'])if(el(key))values[key]=el(key).value.trim().replaceAll('，',',')
  return values
}
function csvNums(text){
  if(!text||text.split(',').some(v=>!v.trim()||!Number.isFinite(+v)))throw Error('请输入逗号分隔的数值。')
  return text.split(',').map(Number)
}
function studyRequest(kind,inputs,action){
  const {depths,bearing,threshold,raySet:ray}=inputs
  const a=csvNums(ray)
  if(!bearing||!Number.isFinite(+bearing)||a.length!==3)throw Error('请核对方位角和声线参数。')
  const args=action==='front'?{options:{section:depths,front:'ct,'+threshold}}:{depths,bearing:+bearing,ray,levels:inputs.studyLevels==='yes'}
  if(kind==='transect')Object.assign(args,Transect.request(inputs))
  else if(kind!=='batch')Object.assign(args,{src:inputs.studySrc,indices:csvNums(inputs.fileOrder).map(i=>i-1),compare:kind==='compare',science:{topM:a[0],bottomM:a[1],angleDeg:a[2]}})
  return args
}
async function computeStudy(kind,inputs,action,stagedFiles,builtin=!stagedFiles&&currentData?.builtin===true){
  const args=studyRequest(kind,inputs,action)
  const payload=stagedFiles?{...args,stagedFiles}:args
  if(args.src==='loaded')payload.filters=directoryInfo?.filters||{}
  if(kind==='transect')return {args,...await ask('transect',{...payload,builtin})}
  const answer=kind!=='batch'?await ask('snapshot',payload):{rows:await ask(action==='run'?'study':'hydro',payload)}
  return {args,...answer}
}
async function runStudyUI(action){
  readStudy()
  const key=++lastJob
  if(jobOutput)invalidResults.add(jobOutput)
  dataJob=key
  const inputs=readStudy({})
  const button=$('[data-act='+action+']')
  el('toast').classList.remove('visible')
  if(button)button.disabled=true
  let answer
  try{
    answer=await computeStudy(studyKind,inputs,action)
  }catch(error){
    if(lastJob!==key||topic!=='study')return
    throw error
  }finally{if(dataJob===key)dataJob=null;if(button)button.disabled=false}
  if(lastJob!==key||topic!=='study')return
  if(JSON.stringify(inputs)!==JSON.stringify(readStudy({})))throw Error('参数已更改，请重新计算。')
  jobOutput=answer
  if(studyKind==='transect')Transect.start()
  studyFormat=answer.snapshot?'snapshot':'results';chartAt=0;scene.pulse=0;panel()
  notify('复算完成，共 '+answer.rows.length+' 条输出')
}
function sectionResults(out){
  const {rows,comparison,snapshot}=jobOutput||{}
  if(studyKind==='transect')return Transect.results(out)
  if(!rows?.length){
    sourceText='联合复算使用当前批次。选「目录核验与快照」可复算北大西洋双站，并导出可回放的断面。'
    return out
  }
  const sections=rows.filter(r=>r.kind==='section_station'),front=rows.find(r=>r.kind==='front_summary')
  if(front)out.metrics.unshift(['锋面候选',front.candidates,'处'],['可判定区间',front.eligible,'个'])
  if(snapshot)sourceText='已核对目录、观测时刻、经纬度和输入文件。可通过顶部导入重放快照，需保留相同批次的原始文件。'
  if(comparison)sourceText='按浮标、方向和共同深度配对，差值为本次减上次。'
  if(comparison||sections.length){
    const a=comparison?.stations||sections
    out.metrics[0]=['参与计算',sections.length,'站']
    const fieldList=[['ct_c','保守温度','°C'],['sa_g_kg','绝对盐度','g/kg'],['rho_kg_m3','原位密度','kg/m³'],['sigma0_kg_m3','位密度异常','kg/m³'],['speed_m_s','声速','m/s']]
    out.charts=fieldList.map(([key,title,u])=>({fieldKey:key,title:title+(comparison?'变化':'断面'),xUnit:u,yUnit:'m',depth:true,series:a.map(s=>({
      name:s.wmo+(s.cycle?' / '+s.cycle:''),points:s.levels.map((l,i)=>[comparison?l.delta?.[key]:l[key],l.depth_m,i>0&&(comparison?!s.levels[i-1].delta:s.levels[i-1][key]==null)]).filter(p=>Number.isFinite(p[0]))
    })).filter(s=>s.points.length)})).filter(c=>c.series.length)
  }
  return combinedStudy(out,jobOutput)
}
function dataBindings(){
  const on=(key,handler)=>{const n=el(key);if(n)n.onchange=()=>handler(n.value)}
  on('cfFile',v=>{cfSettings={file:v,row:0,name:v==='custom'?'':'TEMP_ADJUSTED',unit:''};cfData=null;readVariable()})
  on('cfName',v=>{cfSettings.name=v.trim();cfSettings.row=0;cfSettings.unit='';readVariable()})
  if(el('cfUnit'))el('cfUnit').disabled=cfData?.kind==='signature'
  on('cfUnit',v=>{cfSettings.unit=cfData?.kind==='signature'?'':v;readVariable()})
  on('cfRow',v=>{if(!cfData?.shape)return;cfSettings.row=clamp(Math.floor(+v||1)-1,0,cfData.shape[0]-1);el('cfRow').value=cfSettings.row+1;calculate()})
  on('catSrc',v=>{queryValues=readQuery();catalogSource=v;catalogMode='results';catalogTrack=indexData=null;panel();doDataAction('search')})
  on('catView',v=>{queryValues=readQuery();catalogTrack=indexData=null;catalogView=v;if(v==='track'){
    if(catalogSource==='current')catalogSource='demo'
    if(!queryValues.wmo)queryValues.wmo=station.id
  }panel();doDataAction('search')})
  on('catalogMode',v=>catalogMode=v)
  on('studyKind',v=>{
    ++lastJob;readStudy();studyKind=v;jobOutput=null;chartAt=0
    if(v==='transect'&&studyInputs.depths==='10,50,200,700')studyInputs.depths='10,50,100,200,300,700'
    panel();calculate()
  })
  on('surveyLine',()=>{++lastJob;readStudy();jobOutput=null;chartAt=0;panel();calculate()})
  on('studyFormat',v=>studyFormat=v)
  on('seriesGroup',v=>{seriesOutput.group=v;chartAt=0;scene.pulse=0;calculate()})
}
function saveBlob(blob,name){
  const a=document.createElement('a'),url=URL.createObjectURL(blob)
  a.href=url;a.download=name;a.click();setTimeout(()=>URL.revokeObjectURL(url),5000)
}
async function exportCurrent(){
  try{
    if(busy||!currentResult()||!exportData||topic==='study'&&!jobOutput)
      throw Error('请先用当前设置完成计算或筛选。')
    if(topic==='catalog'&&catalogMode!=='results'&&catalogSource!=='current'){
      const patch=catalogMode==='patch'
      const data=await ask('cache',{src:catalogSource,patch})
      saveBlob(data,patch?'Tethys-update.json':'Tethys-catalog.bin')
    }else if(topic==='study'&&studyFormat==='snapshot'&&jobOutput?.snapshot){
      saveBlob(new Blob([jobOutput.snapshot],{type:'application/json'}),'Tethys-section.json')
    }else if(exportData)saveJSON(exportData,topic)
    el('toast').classList.remove('visible')
  }catch(e){notify('导出未完成。'+e.message)}
}
function cfControls(){
  const files=(currentData?.localCast?[]:currentData?.names||[]).map((n,i)=>[String(i),n])
  if(variableFile)files.unshift(['custom',variableFile.name])
  const units=[['','保持原单位'],['K','K'],['degree_Celsius','°C'],['Pa','Pa'],['dbar','dbar'],['m','m'],['km','km']]
  return dataMenu('cfFile','本地文件',files,cfSettings.file??'0')+
    (cfData?.variables?.length?dataMenu('cfName','变量',cfData.variables.map(k=>[k,k]),cfSettings.name):
      inp('cfName','变量名 · 经典格式留空只查格式',cfSettings.name))+
    dataMenu('cfUnit','输出单位',units,cfSettings.unit)+
    (cfData?.shape?.length===2?inp('cfRow','第几行 · 1–'+cfData.shape[0],cfSettings.row+1):'')
}
async function decodeVariable(file,name,unit){
  const sig=new Uint8Array(await file.slice(0,4).arrayBuffer())
  if(sig[0]===67&&sig[1]===68&&sig[2]===70){
    if(file.size>16777216)throw Error('经典 NetCDF 文件上限为 16 MiB。')
    const bytes=new Uint8Array(await file.arrayBuffer())
    const variable=JSON.parse(Extra.variable(bytes,name,name?unit:''))
    // A failed conversion can still report the file format. Keep the unit editable for retry.
    return variable||{...JSON.parse(Extra.variable(bytes,'','')),kind:'error',error:true}
  }
  return ask('hdf',{file,name,unit})
}
let cfVersion=0
async function readVariable(){
  const id=++cfVersion,previous=cfData
  cfData=null
  if(el('cfFile')){panel();calculate()}
  if(currentData?.localCast&&cfSettings.file!=='custom'){cfData={fileName:'请从顶部导入 NetCDF 文件',format:'—'};calculate();return}
  const file=cfSettings.file==='custom'?variableFile:await ask('fileAt',{index:Number(cfSettings.file||0)})
  if(!file||id!==cfVersion||topic!=='variable')return
  const {name,unit}=cfSettings
  let next
  try{
    next=await decodeVariable(file,name,unit)
  }catch(e){
    next={error:true,message:e.message,variables:previous?.variables,format:previous?.format||'—',size_bytes:file.size}
  }
  if(id!==cfVersion||topic!=='variable')return
  cfData=next;cfData.fileName=file.name
  if(next.kind==='signature')cfSettings.unit=''
  if(next.name)cfSettings.name=next.name
  cfSettings.row=clamp(Math.floor(cfSettings.row)||0,0,(cfData?.shape?.[0]||1)-1)
  chartAt=0;panel();calculate()
  if(next.grid)cameraTo(0)
  else if(!next.error)approachTopic()
}
function cfResults(out){
  sourceText='读取 CDF-1 / CDF-2 数值变量，保留原始缺测位置。此处不执行 Argo 质控。'
  if(!cfData){sourceText='正在读取变量…';return out}
  const c=cfData
  if(c.format==='HDF5')sourceText='HDF5 数值变量 · '+(c.originalShape?.length>2?'前几维按原顺序展开为行。':'')+'缺测值保留为空。'
  if(c.kind==='signature')sourceText='已识别经典 NetCDF 格式。输入变量名后可读取数值和转换单位。'
  if(c.error)sourceText=c.message||'无法读取该变量，请核对名称和单位。经典 NetCDF 支持一维或二维数值变量。'
  out.metrics=[['容器',c.format,''],['文件',c.fileName,'']]
  out.download={variable:c}
  if(c.error)out.extra='<section class="hint">'+esc(sourceText)+'</section>'
  if(!c.values){if(c.size_bytes)out.metrics.push(['文件大小',fmt(c.size_bytes/1024,1),'KiB']);return out}
  out.metrics.push(['数组形状',(c.originalShape||c.shape).join(' × '),''],['缺测元素',c.missing,'个'],['原单位',c.source_units||'—',''],['缩放系数',c.scale_factor,''],['偏移量',c.add_offset,''])
  if(c.grid){
    const g=c.grid
    const lat=g.lat+g.dy*(cfSettings.row%g.ny)
    out.metrics.push(['图层',Math.floor(cfSettings.row/g.ny)+1,'/ '+g.layers],['当前纬线',fmt(Math.abs(lat),4)+'°',lat<0?'S':lat>0?'N':''])
    sourceText+=' 地球颜色表示当前层的有效值，白线标出所选纬度。'
  }
  const cols=c.shape.at(-1),start=c.shape.length===2?cfSettings.row*cols:0
  const points=[],a=c.values
  let gap=true
  const step=Math.max(1,Math.ceil(cols/2400))
  for(let i=0;i<cols;i+=step){
    let lo=-1,hi=-1,broken=false
    for(let j=i;j<Math.min(i+step,cols);j++){
      if(a[start+j]==null){broken=true;continue}
      if(lo<0||a[start+j]<a[start+lo])lo=j
      if(hi<0||a[start+j]>a[start+hi])hi=j
    }
    if(lo<0){gap=true;continue}
    for(const k of [...new Set([lo,hi])].sort((x,y)=>x-y)){points.push([k,a[start+k],gap||broken]);gap=false}
    gap=broken
  }
  if(points.length){
    const chart={title:c.name,xUnit:'下标',yUnit:/^(degC|degrees?_Celsius)$/i.test(c.units)?'°C':c.units||'',series:[{name:c.name,points}]}
    if(c.grid){
      const g=c.grid,lat=g.lat+g.dy*(cfSettings.row%g.ny)
      chart.title+=' · '+fmt(Math.abs(lat),4)+'°'+(lat<0?'S':lat>0?'N':'')
      chart.xUnit='经度 (°E)'
      for(const p of points)p[0]=g.lon+p[0]*g.dx
      if(g.dx<0)chart.xy=true
      chart.xFmt=x=>{
        const lon=((x+540)%360)-180
        return fmt(Math.abs(lon),4)+'°'+(Math.abs(lon)===180?'':lon<0?'W':lon>0?'E':'')
      }
    }
    out.charts=[chart]
  }else sourceText+=' 当前行无有效观测。'
  if(step>1)sourceText+=' 长曲线按区间保留极值，导出含所有元素。'
  out.extra=table(['维度','长度'],(c.originalAxes||c.axes).map((v,i)=>[v,(c.originalShape||c.shape)[i]]))
  return out
}
function showDataError(e){
  const en=String(e.message||e)
  const messages=[
    [/^Invalid series data/i,'请核对时序文件的格式、顺序和时间范围。'],
    [/^Wrong series file count/i,'文件数量不符，请按说明选择时序文件。'],
    [/^Catalog file too large/i,'目录文件或解压后内容超过 512 MiB，请分批导入。'],
    [/query|index\./i,'请核对目录格式、日期、浮标编号和坐标范围。'],[/snapshot|disagree|manifest/i,'快照与原文件或目录不一致，请核对来源、站序和文件版本。'],[/identities|same salinity|cycle per float|common section/i,'请用相同浮标和方向、共同深度，每站只选一个周期。'],[/cache|patch/i,'缓存或更新文件无效，请检查文件与原缓存是否匹配。']]
  return messages.find(([k])=>k.test(en))?.[1]||en
}
