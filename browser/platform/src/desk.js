const modes=[
 ['view','三维海洋','globe',['overview','terrain']],
 ['argo','Argo 剖面','profile',['profile','ts','stability','compare']],
 ['audio','水下声学','sound',['ray','multipath','bottom','channel','coverage','propagation']],
 ['ocean','海洋动力','wave',['waves','tides','currents','drift','hydro','mixing','modes','tsunami','surge','estuary','offshore']],
 ['clim','气候与海冰','temp',['heat','enso','climate','regional','sealevel','seaice']],
 ['eco','生态环境','leaf',['oxygen','carbonate','optics','chlorophyll']],
 ['data','数据中心','data',['quality','catalog','study','series','variable']]
]
const labs=[...earthLabs,...oceanLabs]
const names={regional:'区域变化',propagation:'沿程传播',bottom:'斜坡触底',channel:'声道折返与反射',coverage:'垂向声学覆盖',variable:'NetCDF 变量',overview:'地球与水层',terrain:'海底地形',profile:'海水物性',ts:'温盐图',stability:'层结稳定性',compare:'定深对比',ray:'折射声线',multipath:'多径与传播损失',quality:'观测质控',catalog:'浮标目录',study:'联合分析',series:'时序文件',...Object.fromEntries(labs.map(x=>[x.id,x.name]))}
const fields={t:['保守温度','°C'],s:['绝对盐度','g/kg'],rho:['原位密度','kg/m³'],c:['声速','m/s']}
const labValues=Object.fromEntries(labs.map(k=>[k.id,Object.fromEntries(k.params.map(p=>[p.key,p.value]))]))
const lightLab=labs.find(l=>l.id==='optics').radiometry
const measuredLight=()=>topic==='optics'&&labValues.optics.kind!=='model'
const oxygenLab=labs.find(l=>l.id==='oxygen').bgc
const measuredOxygen=()=>topic==='oxygen'&&oxygenLab.active(labValues.oxygen)
const numbers=(key,label,unit,min,max,step,value)=>({key,label,unit,min,max,step,value})
const $=s=>document.querySelector(s)
let mode=modes[0],topic='overview',stations=ProfileEngine.profiles,station=stations[0],ac=stationDefaults(station)
let result,analysis,field='t',depthCursor=100,other=1,showRays=true,chartAt=0,sourceText='',currentData,indexData,exportData,jobOutput,seriesOutput
let activeTheme={},pendingCalc=0,notifyTimer,lastDraw=0,changed=false
const isLab=()=>{const lab=labs.find(x=>x.id===topic);return lab&&(externalLab(topic,lab,labValues[topic])||lab)}
const advancedSound=()=>['bottom','channel','coverage'].includes(topic)
const isArrival=()=>topic==='multipath'||topic==='coverage'
const hasRay=()=>topic==='overview'||mode[0]==='audio'&&topic!=='propagation'
const mobile=matchMedia('(max-width:930px)')
const locName=p=>p.name||localMap(p)?.region||({'5900400':'南太平洋','6902746':'北大西洋','6902757':'北大西洋','5904468':'南大洋','5904676':'南印度洋','6904086':'北冰洋'})[p.id]||'Argo'
const coords=p=>Math.abs(p.lat).toFixed(3)+'° '+(p.lat<0?'S':'N')+'　'+Math.abs(p.lon).toFixed(3)+'° '+(p.lon<0?'W':'E')
function stationName(p){
  const label=p.localCast?p.name:locName(p)+(locName(p)==='Argo'?' ':' · ')+p.id+' / '+p.cycle+(p.profile?' #'+p.profile:'')
  const span=p.rows?.length?fmt(p.rows[0].z,1)+'–'+fmt(p.rows.at(-1).z,1)+' m':''
  return [label,p.date,span].filter(Boolean).join(' · ')
}
const heading=(i,t)=>'<h2>'+ico(i)+esc(t)+'</h2>'
const option=(v,t,on)=>'<option value="'+esc(v)+'"'+(on?' selected':'')+'>'+esc(t)+'</option>'
const datatitle=(id,val)=>'<div class="row"><span>'+esc(id)+'</span><span>'+esc(val)+'</span></div>'
const switcher=(key,text,on)=>'<label class="check">'+esc(text)+'<input type="checkbox" data-check="'+key+'" '+(on?'checked':'')+'></label>'
const btn=(act,t,icon='')=>'<button class="flat" data-act="'+act+'">'+(icon?ico(icon):'')+esc(t)+'</button>'
function notify(t){
  clearTimeout(notifyTimer);el('toast').textContent=t;el('toast').classList.add('visible')
  notifyTimer=setTimeout(()=>el('toast').classList.remove('visible'),3600)
}
function setSlider(input){
  const fill=100*(input.value-input.min)/(input.max-input.min||1)+'%'
  if(input.style.getPropertyValue('--v')!==fill)input.style.setProperty('--v',fill)
}
function selectList(id,opts,v,title){
  return '<select id="'+id+'" aria-label="'+esc(title)+'">'+opts.map(([k,n])=>option(k,n,k===v)).join('')+'</select>'
}
function param(def,v){
  const {key,label,unit:u,min,max,step,options}=def
  if(options)return '<label class="param">'+esc(label)+selectList('p-'+key,options,v,label)+'</label>'
  return '<label class="param"><span class="row"><span>'+esc(label)+'</span><output id="v-'+key+'">'+esc(fmt(v,4)+unit(u))+'</output></span><input type="range" id="p-'+key+'" min="'+esc(min)+'" max="'+esc(max)+'" step="'+esc(step)+'" value="'+esc(v)+'"></label>'
}
function panel(){
  const lab=isLab(),maxZ=station.rows.at(-1).z,minZ=station.rows[0].z
  const line=Transect.current()
  let html=topic==='regional'||topic==='propagation'||measuredOxygen()||measuredLight()?'':line?Transect.stationMenu(line):'<section><div class="row">'+heading('pin','观测站位')+'<small>'+esc(station.date)+'</small></div>'+
    selectList('station',availableSites().map((p,i)=>[i,stationName(p)]),stations.indexOf(station),'切换剖面')+
    '<div class="meta row"><span>'+coords(station)+'</span><span>'+station.rows.length+' 层</span></div></section>'
  if(topic!=='overview'||mode[0]!=='view'){
    html+='<section>'+heading(mode[2],mode[1])+selectList('topic',mode[3].map(k=>[k,names[k]]),topic,'分析主题')+'</section>'
  }
  if(topic==='overview'||mode[0]==='argo'){
    html+='<section>'+heading('layers','剖面图层')+selectList('field',Object.keys(fields).map(k=>[k,fields[k][0]+'　'+fields[k][1]]),field,'剖面变量')
    html+=switcher('isolines','水层纹理',scene.isolines)+switcher('bed','局部海床',scene.bed)+'</section>'
  }
  let defs=[],values={}
  if(topic==='regional')html+=Regional.controls()
  else if(topic==='propagation')html+=OceanPath.controls()
  else if(hasRay()){
    const ztop=Math.max(1,Math.ceil(minZ)),zbottom=Math.max(ztop,Math.floor(maxZ))
    values=ac
    defs=advancedSound()?acousticControls(topic,station,ac):[topic==='multipath'?numbers('aperture','发射扇区半角','°',0,90,1):numbers('angle','发射角','°',-10,10,.1),numbers('source','声源深度','m',Math.max(.1,Math.floor(minZ)),Math.ceil(maxZ),maxZ<250 ? .1 : 1),
      numbers('frequency','频率','kHz',.1,100,.1)]
    if(!advancedSound()&&topic!=='overview')defs.push(numbers('receiver','接收深度','m',ztop,zbottom,1),numbers('range','水平距离','m',1000,46790,10))
    html+='<section><div class="row">'+heading('sound','声线追踪')+btn('defaults','还原')+'</div>'+switcher('rays',isArrival()?'多径路径':'折射路径',showRays)
    html+=defs.map(d=>param(d,values[d.key])).join('')+'<div class="meta" id="attenuation"></div></section>'
  }else if(lab){
    values=labValues[topic];defs=lab.visibleParams?.(values,station)||lab.params
    let partner=''
    if(topic==='modes'){
      const allowed=values.kind==='observed'?['kind','top','bottom','count','wavelength']:['kind','depth','upper','lower','split']
      defs=defs.filter(x=>allowed.includes(x.key)).map(d=>['top','bottom'].includes(d.key)?{...d,min:Math.ceil(minZ),max:Math.floor(maxZ)}:d)
      if(values.kind==='observed'){
        values.top=clamp(values.top,Math.ceil(minZ),Math.floor(maxZ)-1)
        values.bottom=clamp(values.bottom,values.top+1,Math.floor(maxZ))
      }
    }
    if(topic==='hydro'&&values.kind==='observed'&&values.method!=='transect'){
      partner='<label class="param">第二站'+selectList('other',stations.map((p,i)=>[i,stationName(p)]).filter(([i])=>i!==stations.indexOf(station)),other,'第二站')+'</label>'
    }
    if(topic==='hydro'&&values.kind==='observed'&&values.method==='transect'){
      partner=inp('stationOrder','主剖面序号 · 按测线顺序',values.stationOrder||'')+inp('pressureBounds','分层边界 · dbar',values.pressureBounds||'')+
      '<details><summary>主剖面顺序</summary><div class="hint">'+getOceanSection().map((s,i)=>esc((i+1)+'　'+stationName(s))).join('<br>')+'</div></details>'
    }
    html+='<section><div class="row">'+heading('tune','计算参数')+btn('defaults','还原')+'</div>'+defs.map(d=>param(d,values[d.key])+(d.key==='kind'?partner:'')).join('')+'</section>'
  }else if(mode[0]==='argo'){
    values=ac
    defs=topic==='profile'?[numbers('top','积分上界','m',Math.ceil(minZ),Math.floor(maxZ),1),numbers('bottom','积分下界','m',Math.ceil(minZ),Math.floor(maxZ),1)]:[]
    if(topic!=='profile')defs.push(numbers('cursor','观测深度','m',Math.ceil(minZ),Math.floor(maxZ),1))
    html+='<section>'+heading('tune',topic==='profile'?'水柱积分':'定深取样')
    if(topic==='compare')html+=selectList('other',stations.map((p,i)=>[i,stationName(p)]).filter(([i])=>i!==stations.indexOf(station)),other,'对比剖面')
    html+=defs.map(d=>param(d,d.key==='cursor'?depthCursor:values[d.key])).join('')+'</section>'
  }else if(mode[0]==='data'||topic==='terrain')html+=dataControls()
  if(topic==='overview')html+='<section>'+heading('compass','三维场景')+selectList('topic',mode[3].map(k=>[k,names[k]]),topic,'三维场景')+'</section>'
  html+='<section class="hint" id="source"></section>'
  el('controls').innerHTML=html
  dataBindings()
  for(const k of ['stationOrder','pressureBounds'])if(el(k))el(k).onchange=e=>{values[k]=e.target.value.trim().replaceAll('，',',');if(k==='pressureBounds')panel();calculate()}
  document.body.classList.toggle('sound-file',['bottom','channel'].includes(topic)&&ac.soundSource==='file')
  if(topic==='regional')Regional.bind()
  else if(topic==='propagation')OceanPath.bind()
  else if(el('station'))el('station').onchange=e=>line?Transect.pick(+e.target.value):chooseStation(+e.target.value)
  el('topic').onchange=e=>changeTopic(e.target.value)
  if(el('field'))el('field').onchange=e=>{field=e.target.value;calculate()}
  if(el('other'))el('other').onchange=e=>{other=+e.target.value;calculate()}
  for(const d of defs){
    const input=el('p-'+d.key)
    if(!d.options)setSlider(input)
    if(d.key==='coverWater')input.onchange=()=>{panel();calculate()}
    input.oninput=()=>{
      const v=d.options?d.options[input.selectedIndex][0]:Number(input.value)
      if(!d.options){setSlider(input);el('v-'+d.key).textContent=fmt(v,4)+unit(d.unit)}
      if(d.key==='cursor')depthCursor=v
      else values[d.key]=v
      if(d.options&&(lab?.visibleParams||topic==='modes'||advancedSound())){
        chartAt=0
        if(topic==='hydro'&&d.key==='method'&&v==='transect'&&currentData?.builtin&&values.stationOrder==null)values.stationOrder='2,9'
        if(topic==='hydro'&&d.key==='kind'&&v==='observed'){
          if(currentData?.builtin){
            const i=stations.findIndex(p=>p.key==='6902746/1/0/A')
            const j=stations.findIndex(p=>p.key==='6902757/1/0/A')
            if(i>=0&&j>=0){
              chooseStation(station===stations[j]?j:i)
              return
            }
          }
          selectNeighbour()
        }
        panel();calculate();return
      }
      if(d.key==='top'||d.key==='bottom'){
        const key=d.key==='top'?'bottom':'top'
        if(values.top>=values.bottom){
          values[key]=clamp(v+(key==='top'?-1:1),d.min,d.max)
          if(values[key]===v)values[d.key]=v+(key==='top'?1:-1)
          for(const k of ['top','bottom']){
            const node=el('p-'+k);node.value=values[k]
            setSlider(node);el('v-'+k).textContent=values[k]+' m'
          }
        }
      }
      if(!pendingCalc)pendingCalc=requestAnimationFrame(()=>{pendingCalc=0;calculate()})
    }
  }
  for(const t of el('controls').querySelectorAll('[data-check]'))t.onchange=()=>{
    if(t.dataset.check==='rays'){
      showRays=t.checked;scene.rays=showRays
      calculate();return
    }
    scene[t.dataset.check]=t.checked
    syncTimeline();redraw()
  }
}
function applyField(second,station,field){
  let lo=Infinity,hi=-Infinity
  for(const p of [station,second])if(p)for(const r of p.rows){lo=Math.min(lo,r[field]);hi=Math.max(hi,r[field])}
  const b=!Number.isFinite(lo)?[0,1]:field==='t'&&lo>=0&&hi<16.5?[0,16.5]:[Math.floor(lo*10)/10,Math.ceil(hi*10)/10+.001]
  updateField(station.rows,field,b)
  const [title,unit]=field==='par'?['PAR','µmol m⁻² s⁻¹']:field==='o2'?['溶解氧','mg/L']:fields[field]||['位密度异常','kg/m³']
  el('legendName').textContent=title+' ('+unit+')'
  el('scaleLabels').innerHTML=Array.from({length:5},(_,i)=>'<span>'+fmt(b[0]+i*(b[1]-b[0])/4,b[1]-b[0]<4?2:1)+'</span>').join('')
  el('loc').innerHTML='<strong>'+esc(locName(station))+' · '+esc(station.id)+'</strong><br>'+coords(station)
  el('label').textContent=station.localCast?station.name:'Argo '+station.id+' / '+station.cycle
}
function selectNeighbour(){
  // Preselect a valid partner without replacing a user's own observation group.
  // The section solver checks QC, reference level, distance and time limits.
  const lab=isLab()
  if(topic!=='hydro'||labValues.hydro.kind!=='observed')return
  const match=stations.findIndex(p=>{
    if(p===station||p.id===station.id||Math.abs(p.juld-station.juld)>1)return false
    try{return !!lab.calc({...labValues.hydro,method:'velocity'},station,p).download?.geostrophic?.length}
    catch{return false}
  })
  if(match>=0)other=match
}
function stationDefaults(p){
  const a=ProfileEngine.defaults(p),lo=Math.ceil(p.rows[0].z),hi=Math.floor(p.rows.at(-1).z)
  // On short casts a sound-speed minimum at the last sample can stop
  // the default ray immediately. Use an interior observation for the demo.
  if(p.rows.length>2&&hi<250&&a.source===p.rows.at(-1).z){
    const z=lo+(hi-lo)/3
    a.source=p.rows.slice(1,-1).reduce((a,b)=>Math.abs(b.z-z)<Math.abs(a.z-z)?b:a).z
  }
  if(hi>lo){
    a.top=clamp(a.top,lo,hi-1)
    a.bottom=clamp(a.bottom,a.top+1,hi)
  }
  return a
}
function chooseStation(i,overview=false,source=null){
  interruptFocus()
  if(previousBatch&&i>=stations.length){
    i-=stations.length
    ask('activate')
    loadBatch(previousBatch,false,true)
    previousBatch=null
  }
  nearbySource=source||stations[i]?.origin||null
  scene.pulse=0
  station=stations[i]||stations[0];other=i?0:Math.min(1,stations.length-1)
  if(!overview)selectNeighbour()
  ac=stationDefaults(station)
  siteLat=station.lat*Math.PI/180;siteLon=station.lon
  defaultLat=clamp(siteLat+.22,-1.52,1.52)
  globeYaw=0;globeLat=defaultLat
  depthCursor=clamp(100,station.rows[0].z,station.rows.at(-1).z)
  scene.focus=-1;surfaceData=terrainJob=null
  if(source)changeTopic('profile')
  else if(overview)changeTopic('overview')
  else{panel();calculate()}
}
function changeTopic(id,restoring=false){
  const group=modes.find(g=>g[3].includes(id))
  if(!group)return
  if(topic!==id){++lastJob;++cfVersion;if(!restoring)chartFolded=false}
  dismissChoices()
  Locale.setTopic(id)
  topic=id;mode=group;activeTheme[group[0]]=id
  if(!restoring){
    chartAt=0;scene.pulse=0;scene.focus=-1
    if(id==='hydro')selectNeighbour()
  }
  clearPin()
  el('readings').querySelector('details')?.removeAttribute('open')
  for(const t of document.querySelectorAll('nav button')){
    t.classList.toggle('active',t.dataset.tab===group[0]);t.setAttribute('aria-pressed',t.dataset.tab===group[0])
  }
  if(!restoring){
    if(id==='catalog')cameraTo(0)
    else if(id==='variable'){cfData=null;readVariable().catch(e=>notify(e.message))}
  }
  el('controls').scrollTop=0;el('readings').scrollTop=0
  if(id!=='study')el('toast').classList.remove('visible')
  if(!restoring&&id==='regional')return Regional.start()
  if(!restoring&&id==='propagation')return OceanPath.start()
  panel();calculate()
  // Variable files select a camera after the asynchronous read identifies the grid.
  if(!restoring&&id!=='catalog'&&id!=='variable')approachTopic()
}
function globalChart(){
  return !!(motion?.fixes||motion?.grid||result?.regional||result?.propagation||result?.transect||topic==='variable'&&cfData?.grid)
}
function approachTopic(){
  if(!animation&&targetLevel<.57&&!globalChart())cameraTo(1)
}
function chartDepth(k,p=station){
  return {title:fields[k][0]+'剖面',depth:true,observed:true,xUnit:fields[k][1],yUnit:'m',series:[{name:fields[k][0],points:p.rows.map((r,i)=>[r[k],r.z,i>0&&r.level!==p.rows[i-1].level+1])}]}
}
function atDepth(p,z){
  const rows=p.rows,i=rows.findIndex(r=>r.z>=z)
  if(i<0)return null
  const a=rows[i-1],b=rows[i]
  if(b.z===z)return b
  if(!a||b.z-a.z>100||b.level!==a.level+1)return null
  return Object.fromEntries(Object.keys(fields).map(k=>[k,a[k]+(b[k]-a[k])*(z-a.z)/(b.z-a.z)]))
}
function profileResults(){
  if(advancedSound()){
    const view=acousticResults(topic,station,ac)
    analysis=view.analysis;configureSoundScale();updateRays(analysis);sourceText=view.source
    if(topic!=='bottom'&&sample.rays.length)view.charts.unshift(rayChart())
    return view
  }
  // Preserve the original acoustic boundary for pre-existing nearby experiments.
  const g=legacyAcoustics.has(station)?null:localMap(station)
  analysis=ProfileEngine.analyze(station,g?{...ac,water:g.z[g.z.length>>1]}:ac)
  const r=analysis
  if(hasRay()){
    updateRays(r)
    if(el('v-source'))el('v-source').textContent=fmt(r.source,1)+' m'
    if(el('v-angle'))el('v-angle').textContent=fmt(r.angle,1)+'°'
    if(el('attenuation')){
      const stop={edge:'观测边界',gap:'缺测层',limit:'事件上限',critical:'临界点'}[r.raw.stop]
      const note=stop&&showRays&&!isArrival()&&Number.isFinite(r.raw.distance)?
        '主声线在 '+fmt(r.raw.distance,1)+' m 处到达'+stop+'。':''
      el('attenuation').textContent=note+'估计吸收系数　'+r.raw.absorption.toFixed(3)+' dB/km'
    }
  }
  const ts={title:'温盐图',stationDepths:station.rows.map(r=>r.z),xUnit:'g/kg',yUnit:'°C',xy:true,scatter:true,series:[{name:'温盐',color:colors[1],points:station.rows.map(p=>[p.s,p.t])}]}
  const rays=rayChart()
  const multi={title:'多径到达与损失',xUnit:'s',yUnit:'dB',xy:true,scatter:true,series:[{name:'路径损失',color:colors[1],points:r.arrivals.map(a=>[a.time,a.loss])}]}
  const n2={title:'浮力频率平方 N²',xUnit:'10⁻⁵ s⁻²',yUnit:'m',depth:true,series:[{name:'N²',points:r.stability.map(([z,n])=>[n*1e5,z])}]}
  const charts={overview:[chartDepth('c'),ts,rays],ray:[rays,chartDepth('c'),multi],multipath:[rays,multi],profile:[chartDepth(field),chartDepth(field==='s'?'t':'s'),n2],ts:[ts,chartDepth('s'),chartDepth('t')],stability:[n2,chartDepth('rho'),chartDepth('t')]}
  sourceText=hasRay()?'声源吸附至实测层。垂直测距从 10 m 起算。频率影响吸收与损失，折射路径由声速剖面决定。':'Argo 实测 · TEOS-10。观测范围外与缺层处暗显。'
  if(!r.rays.length&&hasRay())sourceText='该声源位置没有可追踪的连续观测，请调整深度。'
  if(topic==='multipath')sourceText=r.arrivals.length?
    '采用源层声速，'+(g?'以站点中心水深 ':'假设水深 ')+fmt(r.water,1)+' m 作为平底。按 Thorp 经验式估计吸收。'+(r.raw.higherOrdersPossible?'仅追踪最多 6 次反射的路径。':''):
    '当前扇区没有到达接收点的声线，请增大发射扇区半角。'
  let metrics=r.profileMetrics
  if(topic==='overview')metrics=[r.profileMetrics[0],r.profileMetrics[1],...r.acousticMetrics.slice(0,2),...r.profileMetrics.slice(2)]
  if(topic==='ray')metrics=r.acousticMetrics
  if(topic==='multipath')metrics=[r.acousticMetrics[7],['首达时间',r.arrivals.length?fmt(r.arrivals[0].time,5):'—','s'],r.acousticMetrics[8],r.acousticMetrics[9],r.acousticMetrics[6],['平底模型水深',fmt(r.water,0),'m']]
  if(topic==='stability')metrics=[...r.profileMetrics.slice(4),...r.profileMetrics.slice(0,4)]
  if(topic==='compare'){
    const b=stations[other],a=atDepth(station,depthCursor),second=b&&atDepth(b,depthCursor)
    if(!b||b===station)throw Error('需要两条不同的剖面。请同时导入两份观测文件。')
    metrics=Object.entries(fields).map(([k,[label,u]])=>[label+'差',a&&second?fmt(second[k]-a[k],4):'—',u])
    const change=budgetChange(station,b,ac.top,ac.bottom)
    if(change?.length)metrics.push(...change)
    charts.compare=[field,field==='s'?'t':'s','c'].filter((v,i,l)=>l.indexOf(v)===i).map(k=>{
      const c=chartDepth(k);c.series[0].name=station.localCast?station.name:station.id+' / '+station.cycle
      c.series.push({...chartDepth(k,b).series[0],name:b.localCast?b.name:b.id+' / '+b.cycle});return c
    })
    sourceText='左侧为当前站，右侧为对比站，色标共用。差值按右减左计算。缺层和超过 100 m 的间隔不插值。'
  }else if(['ts','stability'].includes(topic)){
    const a=atDepth(station,depthCursor)
    metrics=[...Object.entries(fields).map(([k,[label,u]])=>[label,a?fmt(a[k],3):'—',u]),...metrics]
  }
  let extra=''
  if(topic==='multipath'&&r.arrivals.length){
    extra='<section>'+heading('sound','到达时刻')+'<div class="arrivals">'+r.arrivals.map((a,i)=>'<div class="row" id="arrival'+i+'"><span class="pathKey" style="--accent:'+rayPalette[pathTint(a)]+'">'+esc(pathName(a))+'</span><span>'+a.time.toFixed(4)+' s</span></div>').join('')+'</div></section>'
  }
  const visible=charts[topic].filter(c=>!c.trace||showRays)
  return {metrics,charts:visible,extra}
}
function metricsHTML(rows){
  const entry=([k,v,u])=>'<div class="row"><span>'+esc(k)+'</span><span><strong>'+esc(v)+'</strong> <small>'+esc(u)+'</small></span></div>'
  return '<div class="metrics">'+rows.slice(0,4).map(entry).join('')+'</div>'+(rows.length>4?'<details><summary>更多指标 · '+(rows.length-4)+'</summary><div class="metrics">'+rows.slice(4).map(entry).join('')+'</div></details>':'')
}
function cycleSummary({earlier:a,later:b,comparison:c}){
  if(!c.spans.length)return '<section class="hint">没有共同连续深度，请检查测氧间隔和观测范围。</section>'
  const length=s=>s.later.last.depth_m-s.later.first.depth_m
  const span=c.spans.reduce((best,s)=>length(s)>length(best)?s:best)
  const x=span.earlier,y=span.later
  const number=(v,d=1)=>v==null?'—':fmt(v,d)
  const row=(name,p,q,diff,d=1)=>'<tr><td>'+name+'</td><td>'+number(p,d)+'</td><td>'+number(q,d)+'</td><td>'+
    (diff>0?'+':'')+number(diff,d)+'</td></tr>'
  const delta=span.delta
  const layer=s=>s.layers.length===1?s.layers[0]:null
  const u=layer(x),v=layer(y)
  return '<section id="cycleSummary">'+heading('layers',c.spans.length===1?'共同深度':'最长共同段')+
    '<div class="meta">'+fmt(x.first.depth_m,1)+'–'+fmt(x.last.depth_m,1)+' m</div>'+
    '<table><thead><tr><th></th><th>周期 '+a.cycle+'</th><th>周期 '+b.cycle+'</th><th>Δ</th></tr></thead><tbody>'+
    row('最低氧 mg/L',x.minimum.oxygen_mg_l,y.minimum.oxygen_mg_l,delta.minimum_mg_l,3)+
    row('最低氧深度 m',x.minimum.depth_m,y.minimum.depth_m,delta.minimum_depth_m)+
    row('温跃层候选 m',x.thermocline?.mid_m,y.thermocline?.mid_m,delta.thermocline_m)+
    row('密跃层候选 m',x.pycnocline?.mid_m,y.pycnocline?.mid_m,delta.pycnocline_m)+
    row('低氧层数',x.layers.length,y.layers.length,delta.layer_count,0)+
    (u||v?row('低氧上界 m',u?.top_m,v?.top_m,delta.top_m)+row('低氧下界 m',u?.bottom_m,v?.bottom_m,delta.bottom_m)+
      row('低氧厚度 m',u?.thickness_m,v?.thickness_m,delta.thickness_m):'')+'</tbody></table></section>'
}
function lightSummary({analysis:a,source:s}){
  const reason={deep_start:'首个有效光照样本深于 2 m。',coverage:'表层连续样本不足。',slope:'表层光照未随深度衰减。',
    scatter:'表层拟合 R² 低于 0.8。',reference:'表层光照过弱或参考值异常。',gap:'观测中断，无法定位首次 1% 交点。',
    short:'连续观测未达到 1% 光照。'}
  const peak=a.chla[a.peak],delta=a.offset_m
  const row=(label,x)=>'<div class="row"><span>'+label+'</span><strong>'+x+'</strong></div>'
  const note=x=>'<p class="hint">'+x+'</p>'
  const same=peak&&a.par.some(r=>r[0]===peak[0])
  return '<section id="lightSummary">'+heading('leaf','光照与叶绿素')+
    (delta==null?'':row(delta===0?'峰值与真光层下界重合':delta<0?'峰值比真光层下界浅':'峰值比真光层下界深',fmt(Math.abs(delta),2)+' m'))+
    (peak?row('叶绿素有效深度',fmt(a.chla[0][0],1)+'–'+fmt(a.chla.at(-1)[0],1)+' m')+
      row('叶绿素最大值',fmt(peak[1],3)+' mg/m³')+
      row('峰值处调整误差',fmt(s.chla.samples[a.peak][3],3)+' mg/m³')+
      (a.peak_par==null?note('峰值处无连续光照观测。'):row(same?'峰值处 PAR · 同层号':'峰值处 PAR · 插值',fmt(a.peak_par,3)+' µmol m⁻² s⁻¹'))+
      (a.edge?note('最大值位于观测段边缘，峰位未确定。'):''):note('无合格的延时校正叶绿素。'))+
    (a.surface==null?'':row('表层 PAR 估计',fmt(a.surface,1)+' µmol m⁻² s⁻¹')+row('上层衰减系数',fmt(a.upper_kd,4)+' m⁻¹'))+
    row('拟合层数 / R²',a.fit_count+' / '+fmt(a.r2,3))+
    (reason[a.status]?note(reason[a.status]):'')+
    note('真光层下界取表层估计光照的 1%。叶绿素最大值仅代表有效样本。')+
    (a.chla.at(-1)?.[0]>Math.max(a.par.at(-1)[0],peak?.[0]||0)?note('图示范围覆盖光照观测和峰值，导出含全部水样。'):'')+'</section>'
}
function pigmentSummary({peak:p,download:{oxygenProfile:o}}){
  const s=p.structure,c=o.chlorophyll
  const row=(title,value)=>'<div class="row"><span>'+title+'</span><strong>'+value+'</strong></div>'
  const offset=z=>z==null?'—':(z>0?'+':'')+fmt(z,2)+' m'
  const cline=(title,g,d)=>row(title,g?fmt(g.mid_m,2)+' m · Δ '+offset(d):'—')
  const bounds=s.layers.length===1?s.layers[0]:null
  return '<section id="pigmentSummary">'+heading('leaf','峰值所在段')+
    row('配对深度',fmt(s.first.depth_m,1)+'–'+fmt(s.last.depth_m,1)+' m')+
    row('段内配对层 / 全部配对层',s.count+' / '+c.accepted)+
    row('峰值处调整误差',fmt(p.error_mg_m3,3)+' mg/m³')+
    cline('温跃层候选',s.thermocline,p.thermocline_offset_m)+
    cline('密跃层候选',s.pycnocline,p.pycnocline_offset_m)+
    row('低氧上界',!s.layers.length?'未见低氧':bounds?.top_m!=null?
      fmt(bounds.top_m,2)+' m · Δ '+offset(p.hypoxia_top_offset_m):s.layers.length>1?'多层':'未知')+
    '<div class="meta">Δ 为峰值深度减去对应深度，正值表示峰值更深。</div>'+
    (p.edge?'<div class="meta">最大值在观测段边缘，峰位可能超出覆盖。</div>':'')+'</section>'
}
function oxygenStructure({peaks,interpolated,focus}){
  const rows=peaks.map(({label,color,unit,peak:p},i)=>{
    const name='<span style="color:'+color+'">'+label+'</span>'
    if(!p)return '<div class="row">'+name+'<small>无候选区间</small></div>'
    const row='<div class="row">'+name+'<small>'+Number(p.gradient.toPrecision(4))+' '+unit+'</small></div>'
    if(peaks[i+1]?.peak?.mid_m===p.mid_m)return row
    const dz=p.minimum_offset_m
    const relative=dz===0?'与最低氧同深':(dz>0?'比最低氧浅 ':'比最低氧深 ')+fmt(Math.abs(dz),1)+' m'
    const inside=z=>z!=null&&z>=p.top_m&&z<=p.bottom_m
    const bounds=focus.layers.flatMap(l=>[inside(l.top_m)?'低氧上界':'',inside(l.bottom_m)?'低氧下界':'']).filter(Boolean)
    return row+'<div class="row"><strong>'+fmt(p.mid_m,1)+' m</strong><small>'+relative+'</small></div>'+
      '<small>'+fmt(p.top_m,1)+'–'+fmt(p.bottom_m,1)+' m · 中点氧浓度约 '+fmt(p.oxygen_mg_l,3)+' mg/L</small>'+
      (bounds.length?'<div class="crossing">'+[...new Set(bounds)].join(' / ')+'在此区间</div>':'')
  })
  return '<section id="oxygenStructure">'+heading('layers','最低氧所在段 · 跃层候选')+rows.join('')+
    (interpolated?'<div class="meta">区间端点含插值温盐数据。</div>':'')+'</section>'
}
function chartTitle(c){
  return '<div class="row"><h3>'+esc(c.title)+'</h3><span class="unit">'+esc([c.xUnit,c.yUnit].filter(Boolean).join(' · '))+'</span></div>'
}
let chartFolded=false
function foldChart(folded){
  chartFolded=folded
  syncView();redraw()
  const chart=el('feature').hasChildNodes()
  if(folded)el(chart?'showFeature':'showPlayback').focus()
  else (chart?$('[data-act=fold-chart]'):el('foldPlayback'))?.focus()
}
function exportSettings(lab){
  if(lab)return {...labValues[topic]}
  if(mode[0]==='data'||topic==='regional'||topic==='propagation')return {}
  if(advancedSound()){
    const values={}
    for(const {key} of acousticControls(topic,station,ac))values[key]=ac[key]
    if(topic!=='coverage')values.soundSource=analysis.soundRows?'file':'argo'
    if(topic==='bottom')values.bedMode=ac.bedMode
    return values
  }
  const {source,angle,aperture,range,receiver,frequency,top,bottom}=ac
  return {source,angle,aperture,range,receiver,frequency,top,bottom,field,depthCursor}
}
function calculate(){
  scene.cursorTime=null
  el('readings').removeAttribute('aria-busy')
  PathView.attach(null)
  Regional.detach()
  plots.length=0;result=null;exportData=null
  el('feature').innerHTML=''
  if(el('observationRows'))toggleLayers(false)
  try{
    const line=Transect.current(),route=OceanPath.current(),regional=topic==='regional'
    const oxygen=measuredOxygen()?oxygenLab.result(labValues.oxygen):null
    const light=measuredLight()?lightLab.result(labValues.optics):null
    const anchor=light?.anchor||oxygen?.anchor||(regional?Regional.anchor():route?.sites[0]||(line?line.sites[line.active]:station))
    el('quality').hidden=!!(light||oxygen)
    siteLat=anchor.lat*Math.PI/180;siteLon=anchor.lon
    defaultLat=regional?Regional.latitude:line||route?siteLat:clamp(siteLat+.22,-1.52,1.52)
    const errorPanel=el('rgErrors')?.open
    const lab=isLab(),old=el('readings').scrollTop,wasOpen=$('#readings details')?.open
    highlightBed=-1;bedCursor.set([-1,-1])
    soundDepthScale=advancedSound()?1:stationScale(anchor);soundRange=46790
    modeBand.fill(0);modePeriod=0
    scene.waveHeight=scene.waveSpeed=scene.waveLength=1
    scene.rays=hasRay()&&showRays
    scene.animateChart=!!lab
    scene.focus=['ts','stability','compare'].includes(topic)?depthCursor:-1
    setTrajectory(null)
    placeSites(light||oxygen||regional||line||route||topic==='catalog'&&catalogTrack?null:topic==='catalog'&&indexData?indexData.slice(1,2001):stations)
    el('caption').textContent=lab?'专题数据与观测站背景分别展示':'水层横向变化与局部海床为示意'
    configureProfiles(anchor,light?'par':oxygen?'o2':regional?'t':route?'c':line?Transect.variables[chartAt]?.[0]||'t':field,!!(light||oxygen||regional||line||route))
    if(!advancedSound()&&topic!=='multipath')configureFloor(anchor)
    if(lab){
      sourceText=lab.source
      result=light||oxygen||lab.calc(labValues[topic],station,topic==='hydro'&&labValues.hydro.kind==='observed'?stations[other]:undefined)
      sourceText=result.source||lab.source
      if(light){
        el('caption').textContent=sourceText
        const {source:s}=light.download.lightProfile
        const counts=(name,c)=>[name,c.samples.length,c.rejected.length,c.unsampled]
        result.extra=table(['变量','有效层','剔除层','未采样'],[counts('PAR',s.par),...(s.chla?[counts('Chl a',s.chla)]:[])])
      }else if(oxygen?.cycleRows){
        const {earlier:a,later:b,comparison:c}=oxygen.download.oxygenCycles
        el('caption').textContent='BGC-Argo · '+a.wmo+' · '+a.cycle+' → '+b.cycle
        result.extra=table(['周期','有效层','剔除层','连续观测段'],[a,b].map(o=>[o.cycle,o.accepted,o.rejected.length,o.coverage.length]))+
          table(['起点 m','终点 m','共同深度点'],c.spans.map(s=>[fmt(s.earlier.first.depth_m,1),fmt(s.earlier.last.depth_m,1),s.rows.length]))
      }else if(oxygen?.joint){
        const o=oxygen.download.oxygenProfile
        sourceText+=' '+coords(anchor)
        el('caption').textContent='叶绿素与氧 · '+o.wmo+' / '+o.cycle+' · '+o.date
        result.extra=table(['起点 m','终点 m','配对层','峰值 mg/m³'],o.ecology.map(p=>
          [fmt(p.structure.first.depth_m,1),fmt(p.structure.last.depth_m,1),p.structure.count,fmt(p.mg_m3,3)]))
        const counts=new Map()
        for(const r of o.chlorophyll.rejected)counts.set(r.reason,(counts.get(r.reason)||0)+1)
        const why={chla_range:'叶绿素超限',chla_qc:'叶绿素质控未通过',chla_missing:'缺少调整叶绿素',
          chla_pressure:'叶绿素压力偏移',chla_uncertainty:'叶绿素误差无效',unpaired_oxygen:'无同层有效氧'}
        if(counts.size)result.extra+=table(['剔除原因','层数'],Array.from(counts,([k,n])=>[why[k],n]))
      }else if(oxygen){
        const o=oxygen.download.oxygenProfile
        sourceText+=' '+coords(anchor)
        el('caption').textContent='溶解氧 · '+o.wmo+' / '+o.cycle+' · '+o.date
        const m=x=>x==null?'未知':fmt(x,1)
        const ranges=o.coverage.flatMap(g=>g.layers.map(l=>[m(l.top_m),m(l.bottom_m),m(l.thickness_m)]))
        if(ranges.length>1)result.extra=table(['上界 m','下界 m','厚度 m'],ranges)
        result.extra=(result.extra||'')+table(['起点 m','终点 m','测氧层数'],o.coverage.map(g=>[m(g.first.depth_m),m(g.last.depth_m),g.count]))
        if(o.rejected.length){
          const reasons={doxy_pressure:'测氧压力偏移',doxy_missing:'缺少调整氧',doxy_qc:'氧质控未通过',
            doxy_range:'氧浓度超限',doxy_uncertainty:'氧误差无效',missing:'温盐压缺测',range:'温盐压超限',
            uncertainty:'温盐压误差无效',qc:'温盐压质控未通过'}
          result.extra+=table(['原层号','剔除原因'],o.rejected.map(r=>[r.index,reasons[r.reason]||r.reason]))
        }
      }
      if(topic==='hydro'&&currentData?.builtin&&labValues.hydro.kind==='model')sourceText+=' 切换到「实测双站」可查看北大西洋两支浮标的观测。'
      if(topic==='hydro'&&result.download?.geostrophic){
        el('caption').textContent='相对地转流 · 正值指向两站连线左侧'
      }
      if(topic==='modes'&&result.download?.internalWaves){
        configureWave(result.download.internalWaves,labValues.modes)
        if(modePeriod)sourceText+=' 白线按一阶周期回放，振幅仅作示意。'
      }
      if(result.wave){
        scene.waveSpeed=10/result.wave.period
        scene.waveLength=clamp(result.wave.wavelength/120,.4,1.8)
        scene.waveHeight=clamp(result.wave.height/.10,.25,2.7)
      }
      if(['drift','currents'].includes(topic)){
        result.charts[0].xy=true
        setTrajectory(result.charts[0].series[0].points)
        el('caption').textContent='轨迹等比缩放 · 东向为右，北向为后'
      }
      if(['tides','seaice'].includes(topic))for(const c of result.charts)c.gap=1.1
    }else if(mode[0]==='data'||topic==='terrain')result=dataResults()
    else if(regional)result=Regional.results()
    else if(topic==='propagation')result=OceanPath.results()
    else {
      result=profileResults()
      if(station.localCast&&!analysis?.soundRows)sourceText='本地文本剖面 · 未执行 Argo 质控。'+sourceText.replace('Argo 实测 · TEOS-10。','')
    }
    if(advancedSound())configureSoundFloor()
    else if(topic==='multipath')configureFloor(station)
    const {metrics,charts}=result
    const large=!!lab||['series','variable','study'].includes(topic)||topic==='catalog'&&!!catalogTrack
    if(!charts[chartAt])chartAt=0
    document.body.classList.toggle('analytic',!!result.regional||!!route||large&&charts.length>0)
    scene.animateChart=!!result.regional||!!route||large&&!line&&charts.length>0
    if(large&&!lab)el('caption').textContent=topic==='catalog'?'Argo · 逐周期定位':topic==='study'?'断面复算 · 本地执行':topic==='variable'?'CF · 原始变量':'本地时序 · 原始记录可导出'
    prepareMotion()
    if(!lab&&!regional&&!route&&!['study','series','variable','catalog'].includes(topic)&&!(advancedSound()&&analysis?.soundRows)){
      const map=advancedSound()||topic==='multipath'?null:localMap(station)
      const last=station.rows.at(-1).z
      const range='实测水深范围 '+fmt(station.rows[0].z,2)+'–'+fmt(last,2)+' m'
      const floor=map?map.z[map.z.length>>1]:null
      sourceText=(nearbySource?(nearbySource.entry.file?'Argo GDAC · ':'本地观测 · ')+fmt(nearbySource.distance_km,2)+' km · ':'')+range+
        (floor!=null?' · 模型海床 '+fmt(floor,2)+' m':'')+'。'+
        (floor!=null&&last>floor&&topic!=='terrain'?'该站最深观测超过模型中心水深，请核对定位及地形精度。':'')+sourceText
    }
    el('source').textContent=sourceText
    const info=lab?'计算结果':topic==='overview'?'剖面读数':names[topic]
    let html='<section><div class="row">'+heading('chart',info)+btn('export','导出','export')+'</div>'+metricsHTML(metrics)+'</section>'
    if(light)html+=lightSummary(light.download.lightProfile)
    if(oxygen)html+=oxygen.joint?pigmentSummary(oxygen):oxygen.cycleRows?cycleSummary(oxygen.download.oxygenCycles):oxygenStructure(oxygen)
    if(route){
      PathView.feature(result)
      PathView.attach(result)
    }else if(line){
      Transect.feature(line)
      html+=result.lineHead
    }else if(large&&charts.length){
      const c=charts[chartAt]||charts[0]
      el('showFeature').textContent='展开主图 · '+c.title
      el('feature').innerHTML='<div class="row"><h2>'+esc(c.title)+'</h2><span class="readout" id="readout"></span><button type="button" class="square" data-act="fold-chart" aria-label="收起主图" title="收起主图">'+ico('close')+'</button></div><div class="unit">'+esc('横轴 '+(c.xUnit||'序号')+'　纵轴 '+(c.yUnit||'数值'))+'</div>'+chart(c,true)
    }
    if(!line&&large&&charts.length){
      const main=charts[chartAt]||charts[0]
      html+='<section id="live">'+heading('profile','当前采样')+'<div class="meta" id="pointX"></div>'+main.series.map((s,i)=>'<div class="row" style="--tone:'+colors[i%colors.length]+'"><span>'+esc(s.name)+'</span><span class="val" id="live'+i+'"></span></div>').join('')+
        (oxygen?'<div class="meta" id="waterPair"></div>':'')+'</section>'
    }
    for(const [i,c] of charts.entries()){
      if(large&&i===chartAt&&!line)continue
      const toggle=large&&charts.length>1&&i!==chartAt?'<button class="small" data-focus="'+i+'">置于主图</button>':''
      html+='<section>'+chartTitle(c)+chart(c)+toggle+'</section>'
    }
    el('readings').innerHTML=html+(result.extra||'')
    if(regional){
      Regional.feature(result.regional)
      if(errorPanel)el('rgErrors').open=true
    }
    if(wasOpen&&$('#readings details'))$('#readings details').open=true
    el('readings').scrollTop=old
    attachPlots()
    Transect.attach(line)
    exportData={theme:names[topic],source:sourceText,terrainModel:reliefMap&&anchor.rows.length?terrainMetadata(reliefMap,anchor):topic==='multipath'?{model:'flat',water:analysis.water}:'illustration',profile:{id:station.id,cycle:station.cycle,index:station.profile||0,lat:station.lat,lon:station.lon,date:station.date},
      params:exportSettings(lab),metrics,charts,
      ...(hasRay()?{acoustics:analysis}:{}),...(mode[0]==='argo'?{rows:station.rows}:{}),...(topic==='compare'||topic==='hydro'&&labValues.hydro.kind==='observed'?{secondStation:stations[other]}:{}),...result.download}
    if(light||oxygen){
      exportData.profile={id:anchor.id,cycle:anchor.cycle,index:0,lat:anchor.lat,lon:anchor.lon,date:anchor.date}
      exportData.params=light?{kind:labValues.optics.kind,fit:labValues.optics.fit,gap:labValues.optics.gap}:{kind:labValues.oxygen.kind,threshold:labValues.oxygen.threshold,gap:labValues.oxygen.gap}
    }
    if(advancedSound())exportData.terrainModel=analysis.bed?{model:'section',points:analysis.bed}:{model:'flat',water:analysis.water}
    // A map background is not evidence for a climate index, a regional
    // aggregate, a synthetic model, or an unrelated local file.
    const usesStation=lab?
      ['modes','oxygen','mixing','hydro'].includes(topic)&&labValues[topic].kind==='observed'&&labValues[topic].method!=='transect':
      !regional&&!route&&!['coverage','propagation','study','series','variable','catalog'].includes(topic)&&
      !(advancedSound()&&analysis.soundRows)&&!(topic==='quality'&&!currentData?.profiles.length)
    if(!usesStation&&!light&&!oxygen)delete exportData.profile
    if(!route&&(!usesStation&&!advancedSound()||lab||mode[0]==='data'&&topic!=='terrain'))delete exportData.terrainModel
    if(topic==='hydro'&&labValues.hydro.method==='transect')delete exportData.secondStation
    if(usesStation&&!light&&!oxygen){
      if(nearbySource)exportData.observation=nearbySource
      else if(currentData?.builtin){
        const ref=profileRef(station,currentData)
        if(ref.file)exportData.observation={entry:ref}
      }
    }
  }catch(e){
    if(advancedSound()){soundDepthScale=1;soundRange=46790;sample.rays=[];configureFloor(station)}
    clearMotion()
    modeBand.fill(0);modePeriod=0
    scene.rays=false;scene.animateChart=false;plots.length=0;result=null;exportData=null;sourceText=e.message
    el('source').textContent=sourceText;el('readings').innerHTML='<section><p class="hint">'+esc(e.message)+'</p></section>'
    document.body.classList.remove('analytic')
  }
  localCaption=el('caption').textContent
  controlsOn=undefined
  syncView();redraw()
}
function alignDepth(z){
  for(const q of plots){
    if(!q.atDepth||q.hover)continue
    const p=q.atDepth.get(z)
    if(p)q.move(p)
    else q.hide()
  }
}
function syncTimeline(){
  if(controlsOn!=='science')return
  const x=scene.cursorTime??scene.pulse,main=plots.find(p=>p.big)
  el('scrub').value=Math.round(x*1000);setSlider(el('scrub'))
  const v=el('playValue'),t=el('playLabel')
  if(result?.regional)return Regional.timeline(t,v,x,result.regional)
  if(result?.propagation)return PathView.timeline(t,v,x,result.download.propagation)
  if(main){
    const u=motion?.arrival?arrivalPosition(x):x
    const picked=plots.find(q=>q.hover&&q.point)
    let point=main.point
    if(main.c.cycles){
      const rows=result.cycleRows
      const i=picked?.c.cycles?picked.cycleIndex:Math.round(u*(rows.length-1))
      const r=rows[i]
      for(const q of plots)if(q.c.cycles)q.move(q.series[q.hover?q.cycleSeries:1].points[i])
      scene.focus=r.depth_m
      t.textContent='共同深度';v.textContent=fmt(r.depth_m,2)+' m'
      const ids=s=>s.upper===s.lower?s.upper:s.upper+'–'+s.lower
      el('pointX').textContent=v.textContent+' · '+Locale.translate('原层号')+' '+ids(r.earlier)+' / '+ids(r.later)
      const values=main.series.slice(0,2).map(s=>s.points[i][1])
      const delta=values[1]-values[0]
      const change='Δ '+(delta>0?'+':'')+fmt(delta,4)+unit(main.c.yUnit)
      el('readout').textContent=change
      el('waterPair').textContent=change
      values.forEach((value,k)=>el('live'+k).textContent=fmt(value,4)+unit(main.c.yUnit))
      if(el('live2'))el('live2').textContent=fmt(labValues.oxygen.threshold,2)+' mg/L'
      return
    }
    if(main.c.par){
      const points=main.series[0].points
      const z=(picked?.c.par?picked.point:points[Math.round(u*(points.length-1))])[0]
      scene.focus=z
      t.textContent='采样深度';v.textContent=fmt(z,2)+' m'
      el('pointX').textContent=v.textContent
      for(const q of plots)if(q.c.par){
        const rows=q.series[0].points,r=rows[firstAtOrAfter(rows,z)]
        const exact=r?.[0]===z
        if(exact)q.move(r)
        else q.hide()
        if(q.big)el('readout').textContent=el('live0').textContent=exact?fmt(r[1],4)+unit(q.c.yUnit):'—'
      }
      return
    }
    if(main.c.oxygen){
      const rows=result.joint||result.download.oxygenProfile.levels
      const i=picked?.c.oxygen?picked.series[0].points.indexOf(picked.point):Math.round(u*(rows.length-1))
      const r=rows[Math.max(0,i)]
      for(const q of plots)if(q.c.oxygen)q.move(q.series[0].points[Math.max(0,i)])
      scene.focus=r.depth_m
      t.textContent='采样深度';v.textContent=fmt(r.depth_m,1)+' m'
      el('pointX').textContent=v.textContent+' · '+Locale.translate('原层号')+' '+r.index
      el('readout').textContent=el('live0').textContent=fmt(main.series[0].points[Math.max(0,i)][1],3)+unit(main.c.yUnit)
      const ts=['CT '+fmt(r.ct_c,3)+' °C','σ₀ '+fmt(r.sigma0_kg_m3,3)+' kg/m³']
      const values=result.joint?['Chl a '+fmt(r.mg_m3,3)+' mg/m³','O₂ '+fmt(r.oxygen_mg_l,3)+' mg/L',...ts]:ts
      el('waterPair').textContent=values.filter((_,k)=>!result.joint||k!==chartAt).join(' · ')
      if(el('live1'))el('live1').textContent=fmt(result.download.oxygenProfile.threshold_mg_l,2)+' mg/L'
      return
    }
    if(motion?.fixes){
      const n=motion.fixes.length
      const j=picked?.c.geoTrack?picked.series[0].points.indexOf(picked.point):picked?.c.geoSpeed?picked.point[3]:Math.round(x*(n-1))
      motion.cursor=j
      const fix=catalogTrack.fixes[j]
      const date=fix.entry.observed.slice(0,8).replace(/^(\d{4})(\d{2})(\d{2})$/,'$1-$2-$3')
      const speed=fix.leg?.displacement_m_s
      for(const q of plots){
        const p=q.c.geoTrack?q.series[0].points[j]:Number.isFinite(speed)?[fix.entry.cycle,speed]:null
        if(p)q.move(p)
        else q.hide()
      }
      t.textContent='浮标轨迹';v.textContent='周期 '+fix.entry.cycle
      el('pointX').textContent=date+' · '+coords(fix.entry)
      el('readout').textContent=main.c.geoTrack?coords(fix.entry):fmt(speed,4)+' m/s'
      el('live0').textContent=main.c.geoTrack?'周期 '+fix.entry.cycle:fmt(speed,4)+' m/s'
      return
    }
    if(motion?.sections&&main.c.fieldKey){
      const depths=motion.depths
      const z=picked?.c.fieldKey?picked.point[1]:depths[Math.round(x*(depths.length-1))]
      motion.cursor=motion.index.get(z)
      alignDepth(z)
      point=main.atDepth.get(z)||[NaN,z]
    }
    for(const q of plots){
      if(q.phase)q.phase.setAttribute('transform','translate(0 '+q.Y(0)+') scale(1 '+Math.cos(x*2*Math.PI)+') translate(0 '+(-q.Y(0))+')')
      if(q.hover||motion?.sections&&q.c.fieldKey)continue
      const a=q.series[0].points
      const p=a[Math.round(u*(a.length-1))]
      q.move(p)
      if(q.big)point=p
    }
    const c=main.c
    point=point||main.series[0].points[Math.round(x*(main.series[0].points.length-1))]
    if(!modePeriod&&['mixing','optics','modes'].includes(topic)&&!main.hover&&c.xUnit==='m')scene.focus=point[0]
    const xText=xLabel(point[0],c)
    t.textContent=modePeriod?'一阶周期':c.title;v.textContent=modePeriod?fmt(modePeriod*x,2)+' h':xText
    el('readout').textContent=fmt(point[1],3)+unit(c.yUnit)
    el('pointX').textContent=xText
    if(c.depth){
      el('pointX').textContent=fmt(point[1],3)+unit(c.yUnit)
      el('readout').textContent=xText
      t.textContent='剖面回放';v.textContent=el('pointX').textContent
    }
    if(motion?.arrival){
      t.textContent='传播时间';v.textContent=fmt(x*motion.arrival.at(-1)[1],2)+' min'
    }
    c.series.forEach((s,i)=>{
      const a=s.points
      if(!a.length)return
      let y
      if(c.depth)y=a.find(p=>p[1]===point[1])?.[0]
      else if(c.xy)y=main.point&&a.includes(main.point)?main.point[1]:a[Math.round(x*(a.length-1))][1]
      else{
        const j=firstAtOrAfter(a,point[0])
        if(j>=0&&a[j][0]===point[0])y=a[j][1]
        else if(j>0){
          const [v,b]=a[j-1],[w,d]=a[j]
          if(!a[j][2]&&Number.isFinite(b)&&Number.isFinite(d)&&(s.reference||!c.gap||w-v<=c.gap))y=b+(d-b)*(point[0]-v)/(w-v)
        }
      }
      const text=fmt(y,3)+unit(c.depth?c.xUnit:c.yUnit)
      if(el('live'+i).textContent!==text)el('live'+i).textContent=text
    })
  }else if((topic==='profile'||topic==='quality')&&plots.some(q=>q.atDepth)){
    const hit=plots.find(q=>q.hover&&q.point)
    const row=station.rows[Math.round(x*(station.rows.length-1))]
    const z=hit?hit.depth:row.z
    scene.focus=z
    alignDepth(z)
    t.textContent='逐层观测';v.textContent=fmt(z,1)+' m'
  }else if(plots.some(q=>q.hover&&q.atDepth)){
    const z=plots.find(q=>q.hover&&q.atDepth).depth
    t.textContent='观测深度';v.textContent=fmt(z,1)+' m'
  }else if(hasRay()&&scene.rays){
    const q=plots.find(p=>p.c.trace)||(topic==='bottom'?plots[0]:null),time=x*scene.duration
    const ray=isArrival()?sample.rays[0]:sample.rays.find(a=>a.angle===scene.angle)||sample.rays[0]
    const point=ray&&pointAtTime(ray,time)
    if(q&&!q.hover){
      if(point)q.move([point[0]/1000,point[1]])
      else el('plot'+q.id).querySelector('.cursor').setAttribute('visibility','hidden')
    }
    if(topic==='channel'){
      const durationPlot=plots.find(p=>p.c.yUnit==='s')
      if(durationPlot&&!durationPlot.hover&&point)durationPlot.move([point[0]/1000,time])
    }
    if(topic==='multipath')sample.rays.forEach((a,i)=>el('arrival'+i)?.classList.toggle('arrived',time>=a.time))
    t.textContent=isArrival()?'多径传播':'声线传播'
    v.textContent=ray?time.toFixed(2)+' s':'无路径'
  }
}
window.advance=(dt,now)=>{
  scene.pulse=(scene.pulse+dt/activeDuration())%1
  if(now-lastDraw>45){syncTimeline();lastDraw=now}
  else if(result?.propagation)PathView.timeline(null,null,scene.pulse,result.download.propagation)
}
window.syncPlayer=()=>{
  el('play').innerHTML=ico(scene.playing?'pause':'play')
  const action=scene.playing?'暂停回放':'继续回放'
  el('play').setAttribute('aria-label',action)
  el('play').title=action
}
let controlsOn,localCaption=''
function oceanMap(bed){
  if(animation)cameraTo(0)
  scene.oceanBed=bed
  for(const b of el('oceanView').children)b.setAttribute('aria-pressed',(b.dataset.act==='seabed')===bed)
  redraw()
}
window.syncView=()=>{
  const globe=level<.57
  const grid=topic==='variable'&&cfData?.grid
  const hideOcean=!globe||!!grid
  if(el('oceanView').hidden!==hideOcean)el('oceanView').hidden=hideOcean
  if(canSearchGlobe()&&!pinLoad)loadNearbyPins()
  const help=canSearchGlobe()?(pinsVisible?'点海域查附近观测　点亮点看剖面':'移入或按住地球查看站位'):
    navigator.maxTouchPoints&&mobile.matches?'单指旋转　双指缩放':'拖动旋转　滚轮缩放　双击复位'
  let caption=localCaption
  if(globe){
    if(result?.regional)caption='青框为采样区 · 亮点为有效观测 · 灰点为缺测'
    else if(result?.propagation)caption=result.propagation.slope?'金色为声源 · 正东 20 km':'金色为声源 · 青线为测线'
    else if(result?.transect)caption='金色为所选站 · 青线连接可比较站位'
    else if(grid)caption='白线为当前纬度 · 颜色表示变量值'
    else if(scene.oceanBed&&reliefMap&&radius>=40&&(regionReady||radius>=100))
      caption=radius>=100?'局部海床 · ETOPO 2022 · 52 × 44.8 km':'区域海床 · ETOPO 2022 · 2 km 网格'
    else if(motion?.fixes)caption='浮标逐周期定位'
    else if(!pinsVisible)caption=scene.oceanBed?'海床地形 · ETOPO1':radius<12?'云层为示意':'海面'
    else if(topic==='catalog')caption='灰点仅定位 · 亮点可选'
    else caption=scene.oceanBed?'海床地形 · ETOPO1　金色为当前站':'金色为当前站 · 青色为其他站'
  }
  if(el('caption').textContent!==Locale.translate(caption))el('caption').textContent=caption
  if(el('help').textContent!==Locale.translate(help))el('help').textContent=help
  // Camera changes never overwrite the user's fold or pause preference. Only
  // an expanded, visible replay advances the scientific clock in renderer.js.
  const chart=!!result&&el('feature').hasChildNodes()
  const profile=(topic==='profile'||topic==='quality')&&plots.some(p=>p.atDepth)
  const available=chart?(!globe||globalChart()):!globe&&(profile||hasRay()&&scene.rays&&sample.rays.length)
  const player=!available?'idle':chartFolded?'folded':result?.transect||result?.download?.propagation?.variable.points.length<2?'static':'science'
  if(controlsOn===player)return
  controlsOn=player
  el('stage').classList.toggle('folded',chart&&(!available||chartFolded))
  el('showFeature').hidden=player!=='folded'||!chart
  el('showPlayback').hidden=player!=='folded'||chart
  el('foldPlayback').hidden=chart
  if(motion?.sections||motion?.grid)overlay.hidden=!available||chartFolded
  el('center').dataset.player=player
  syncPlayer()
  syncTimeline()
}
function cameraTo(dst){
  finishReveal();interruptFocus()
  targetLevel=dst
  if(reduceMotion)setLevel(dst)
  redraw()
}
function visibility(l,r){
  if(mobile.matches&&l&&r)r=false
  el('work').classList.toggle('hideL',!l);el('work').classList.toggle('hideR',!r)
  const state={left:[l,'参数面板'],right:[r,'结果面板'],wide:[l||r,'两侧面板']}
  for(const [k,[open,n]] of Object.entries(state)){
    const b=$('[data-act='+k+']');b.title=(open?'收起':'展开')+n
    b.setAttribute('aria-expanded',open);b.setAttribute('aria-label',b.title)
  }
}
function saveJSON(data,prefix){
  const id=result?.regional?'Atlantic-Jan':result?.propagation?.sites[0].id||result?.transect?.sites[result.transect.active].id||data.profile?.id
  saveBlob(new Blob([JSON.stringify(data,null,2)],{type:'application/json'}),'Tethys-'+prefix+(id?'-'+id:'')+'.json')
}
function act(k){
  const l=!el('work').classList.contains('hideL'),r=!el('work').classList.contains('hideR')
  switch(k){
    case 'fold-chart':case 'fold-player':foldChart(true);break
    case 'expand-chart':case 'expand-player':foldChart(false);break
    case 'dismiss-sites':dismissChoices();canvas.focus();break
    case 'left':visibility(!l,mobile.matches?false:r);break
    case 'right':visibility(mobile.matches?false:l,!r);break
    case 'wide':visibility(!(l||r),!(l||r));break
    case 'import':el('importType').value='files';el('importType').onchange();el('files').showModal();break
    case 'export':exportCurrent();break
    case 'surface':case 'seabed':oceanMap(k==='seabed');break
    case 'globe':cameraTo(0);break
    case 'cut':cameraTo(1);break
    case 'reset':finishReveal();globeLat=defaultLat;globeYaw=0;yaw=-.30;pitch=.415;cameraTo(level<.4?0:1);break
    case 'defaults':{
      const lab=isLab()
      if(lab){labValues[topic]=Object.fromEntries(lab.params.map(d=>[d.key,d.value]));chartAt=0}
      else {ac=stationDefaults(station);showRays=true}
      panel();calculate();break
    }
    case 'play':
      finishReveal();scene.playing=!scene.playing;syncPlayer();redraw();break
    case 'replay':
      finishReveal();scene.pulse=0;scene.playing=true;syncTimeline();syncPlayer();redraw();break
    case 'rate':
      scene.speed=scene.speed===2?.5:scene.speed*2;el('rate').textContent=scene.speed+'×';break
    default:doDataAction(k)
  }
}
window.initDesk=pendingData=>{
  for(const item of document.querySelectorAll('[data-icon]'))item.outerHTML=ico(item.dataset.icon)
  $('nav').innerHTML=modes.map(([id,n,i])=>'<button data-tab="'+id+'">'+ico(i)+n+'</button>').join('')
  document.addEventListener('pointerdown',e=>{
    if(!e.target.closest('#stationChoices,.language'))dismissChoices()
  },true)
  function outsidePanel(e){
    if(!mobile.matches||e.target.closest('.toolbar')||el('work').matches('.hideL.hideR'))return
    e.stopPropagation()
    if(e.type==='click'){e.preventDefault();visibility(false,false)}
  }
  el('center').addEventListener('pointerdown',outsidePanel,true)
  el('center').addEventListener('click',outsidePanel,true)
  document.addEventListener('click',e=>{
    const button=e.target.closest('button')
    if(!button)return
    const {tab,act:k,focus,station:s}=button.dataset
    if(button.dataset.pick!==undefined){
      selectPin(+button.dataset.pick);canvas.focus()
    }else if(tab){
      const next=modes.find(g=>g[0]===tab)
      changeTopic(activeTheme[tab]||next[3][0])
      if(mobile.matches)visibility(true,false)
    }else if(k)act(k)
    else if(focus!==undefined){chartFolded=false;chartAt=+focus;calculate();approachTopic();if(mobile.matches)visibility(false,false)}
    else if(s!==undefined){chooseStation(+s);changeTopic('profile')}
  })
  el('scrub').oninput=e=>{
    finishReveal();scene.playing=false;scene.pulse=Number(e.target.value)/1000
    syncTimeline();syncPlayer();redraw()
  }
  function syncCamera(){
    const cut=document.body.classList.contains('local')
    $('[data-act=cut]').classList.toggle('active',cut)
    $('[data-act=globe]').classList.toggle('active',!cut)
    syncTimeline()
  }
  syncCamera()
  new MutationObserver(syncCamera).observe(document.body,{attributes:true,attributeFilter:['class']})
  document.addEventListener('keydown',e=>{
    if(e.key!=='Escape'||el('files').open)return
    el('toast').classList.remove('visible')
    if(!el('stationChoices').hidden){dismissChoices();canvas.focus();return}
    dismissChoices()
    if(el('observationRows')&&!el('work').classList.contains('hideR')){toggleLayers(false);return}
    if(mobile.matches&&(!el('work').classList.contains('hideL')||!el('work').classList.contains('hideR'))){
      visibility(false,false);return
    }
    if(controlsOn==='science'||controlsOn==='static'){foldChart(true);return}
    if(el('work').classList.contains('hideL')&&el('work').classList.contains('hideR')&&!mobile.matches)visibility(true,true)
    else for(const details of document.querySelectorAll('details[open]'))details.open=false
  })
  const resized=()=>visibility(!mobile.matches,!mobile.matches)
  mobile.addEventListener('change',resized);resized()
  syncPlayer();changeTopic('overview');initData(pendingData)
}
