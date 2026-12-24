// Bridge the three acoustic CLI models to the same path objects as ProfileEngine.
// Input distances are horizontal metres. Keep the original levels and elapsed seconds.
let importedAcousticBed=null
let importedSound=null
const soundControlSource=new WeakMap()
function setSoundRows(rows){
  if(!Array.isArray(rows)||rows.length<1||rows.length>65536)throw Error('声速剖面需要 1–65,536 个测点。')
  let minimum=null,interior=null
  const samples=[]
  for(let i=0;i<rows.length;i++){
    const r=rows[i],prev=rows[i-1]
    if(!Number.isInteger(r?.level)||r.level<0||r.level>2147483647||
      !Number.isFinite(r.z)||r.z<0||r.z>12000||!Number.isFinite(r.c)||r.c<1200||r.c>1900||
      i>0&&(r.level<=prev.level||r.z<=prev.z))throw Error('声速剖面第 '+(i+1)+' 个测点无效。请检查层号、深度和声速。')
    if(!minimum||r.c<minimum.c)minimum=r
    if(r.z>0&&r.z<12000&&(!interior||r.c<interior.c))interior=r
    samples.push(r.level,r.z,r.c)
  }
  importedSound={rows,minimum,interior,samples,version:(importedSound?.version||0)+1}
  return rows.length
}
function localSoundFor(id,ac){
  if((id!=='bottom'&&id!=='channel')||ac.soundSource!=='file')return null
  if(!importedSound)throw Error('请先导入声速剖面。')
  return importedSound
}
function setBedText(text){
  if(typeof text!=='string'||text.length>4194304||new TextEncoder().encode(text).length>4194304)throw Error('海底断面文件上限为 4 MiB。')
  const lines=text.replace(/^\uFEFF/,'').trimEnd().split(/\r?\n/)
  if(lines[0]!=='range_m,depth_m')throw Error('首行应为 range_m,depth_m，缺测水深填 NA。')
  if(lines.length<3||lines.length>65537)throw Error('海底断面需要 2–65,536 个测点。')
  const bed=[],decimal=/^[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?$/
  for(let i=1;i<lines.length;i++){
    const pair=lines[i].split(',').map(s=>s.trim()),x=Number(pair[0]),z=pair[1]==='NA'?null:Number(pair[1])
    if(pair.length!==2||!decimal.test(pair[0])||x<0||x>100000||i>1&&x-bed.at(-1)[0]<.001-3e-16*x)
      throw Error('第 '+(i+1)+' 行水平距离无效。范围 0–100,000 m，递增至少 1 mm。')
    if(z!==null&&(!decimal.test(pair[1])||z<=0||z>12000))
      throw Error('第 '+(i+1)+' 行水深应大于 0 且不超过 12,000 m，缺测填 NA。')
    bed.push([x,z])
  }
  importedAcousticBed={bed,version:(importedAcousticBed?.version||0)+1}
  return bed.length
}

function acousticControls(id,station,ac){
  const controls=[]
  const sound=localSoundFor(id,ac)
  if(importedSound&&(id==='bottom'||id==='channel')){
    ac.soundSource=sound?'file':'argo'
    controls.push({key:'soundSource',label:'声速剖面',options:[['argo','当前 Argo'],['file','导入 CSV']]})
  }
  if(id==='bottom'||id==='channel'){
    // Never carry the other cast's depth constraints into a new result.
    const state=soundControlSource.get(ac)||{},version=sound?.version||0
    if(state[id]!=null&&state[id]!==version){
      for(const k of id==='channel'?['channelSource','channelWater']:['bedStart','bedEnd'])delete ac[k]
    }
    state[id]=version
    soundControlSource.set(ac,state)
  }
  const rows=sound?.rows||station.rows,maxZ=rows.at(-1).z
  const source=sound?((id==='channel'&&sound.interior)||sound.minimum).z:ProfileEngine.defaults(station).source
  const base=Math.min(12000,Math.max(1300,Math.ceil(source+100)))
  const minWater=Math.min(12000,Math.floor(source)+1)
  const floor=sound?Math.max(minWater,Math.min(base,Math.ceil(maxZ))):base
  function range(key,label,unit,lo,hi,step,initial){
    if(!Number.isFinite(ac[key]))ac[key]=initial
    controls.push(numbers(key,label,unit,lo,hi,step))
  }
  if(id==='bottom'){
    if(importedAcousticBed){
      if(ac.bedVersion!==importedAcousticBed.version){
        ac.bedVersion=importedAcousticBed.version
        ac.bedMode='file'
      }
      controls.push({key:'bedMode',label:'海底断面',options:[['slope','线性斜坡'],['file','导入断面']]})
    }else ac.bedMode='slope'
    range('bedAngle','发射角绝对值','°',.1,10,.1,3)
    if(ac.bedMode==='slope'){
      range('bedStart','声源处水深','m',minWater,12000,1,floor)
      range('bedEnd','终点水深','m',1,12000,1,Math.max(1,floor-Math.min(200,Math.ceil(floor/6))))
      range('bedRange','斜坡长度','m',1,100000,1,5000)
    }
  }else if(id==='channel'){
    range('channelAngle','发射角','°',-10,10,.1,sound&&source===maxZ?-3:3)
    range('channelSource','声源深度','m',Math.max(0,Math.floor(rows[0].z)),Math.ceil(maxZ),sound ? .001 : 1,sound?source:Math.round(source))
    range('channelWater','平底水深','m',1,12000,1,floor)
    range('channelRange','水平距离','m',1,100000,1,80000)
    range('eventLimit','事件上限','次',1,64,1,12)
  }else if(id==='coverage'){
    range('coverWater','平底水深','m',1,12000,1,100)
    range('coverSource','声源深度','m',.001,ac.coverWater-.001,.001,30)
    range('coverReceiver','接收深度','m',.001,ac.coverWater-.001,.001,30)
    for(const key of ['coverSource','coverReceiver'])ac[key]=Math.min(ac.coverWater-.001,ac[key])
    range('coverRange','水平距离','m',1,100000,1,1000)
    range('coverSpeed','恒定声速','m/s',1200,1900,1,1500)
    range('fanMin','发射角下限','°',-90,90,.1,-12)
    range('fanMax','发射角上限','°',-90,90,.1,12)
    range('coverReflections','最多反射','次',0,16,1,4)
    range('coverAbsorption','沿程吸收','dB/km',0,1000,.1,.5)
    range('surfaceLoss','单次海面损失','dB',0,120,.1,1)
    range('bottomLoss','单次海底损失','dB',0,120,.1,3)
    range('lossLimit','单径损失上限','dB',-1,1000,1,67)
  }else throw Error('未知声学模型。')
  return controls
}

function acousticResults(id,station,ac){
  acousticControls(id,station,ac)
  const sound=localSoundFor(id,ac)
  const rows=sound?.rows||station.rows
  const samples=sound?.samples||rows.flatMap((r,i)=>[r.level??i,r.z,r.c])
  let analysis,source='',extra=''
  const metrics=[],charts=[],download={}
  const put=(name,v,u='',digits=2)=>metrics.push([name,typeof v==='string'?v:fmt(v,digits),u])
  const stop={reflection:'触底',grazing:'相切',corner:'坡折点',bottom_coverage:'海底资料边界',turn:'折返',profile_edge:'剖面边缘',profile_gap:'缺层',critical_sample:'临界采样点',range:'到达目标距离',event_limit:'事件上限'}
  const eventName={turn:'折返',surface:'海面反射',bottom:'海底反射'}
  const coverageName={in_fan:'满足条件',above_limit:'超过损失上限',outside_fan:'扇区外',order_limit:'反射阶次受限'}
  function solve(kind,args,error){
    const value=JSON.parse(Extra[kind](...args))
    if(!value)throw Error(error)
    return value
  }
  function plot(title,xUnit,yUnit,series,opts={}){
    const present=series.filter(s=>s.points.length)
    if(present.length)charts.push({title,xUnit,yUnit,series:present,...opts})
  }
  function profile(settings){
    if(sound){
      const layer=id==='bottom'?sound.minimum:rows.reduce((best,r)=>
        r.z>0&&r.z<12000&&(!best||Math.abs(r.z-settings.source)<Math.abs(best.z-settings.source))?r:best,null)
      if(!layer)throw Error('声道折返需要位于海面和海底之间的声速层。')
      return {...settings,source:layer.z,soundRows:rows,receiver:null,minDepth:rows[0].z,maxDepth:rows.at(-1).z,
        rays:[],arrivals:[],stability:[],metrics,acousticMetrics:metrics,profileMetrics:[],
        raw:{level:layer.level,water:settings.water,valid:rows.length,cMin:sound.minimum.c,zMin:sound.minimum.z}}
    }
    const result=ProfileEngine.analyze(station,settings)
    // Do not present the default fan's separate unbounded cycle, travel time
    // or flat-channel losses as predictions of this constrained model.
    const raw=result.raw
    result.raw=Object.fromEntries(['cMin','zMin','mld','n2','n2Top','n2Bottom','heatGJ','dT','dS','valid','level','water'].map(k=>[k,raw[k]]))
    result.arrivals=[]
    result.metrics=result.acousticMetrics=metrics
    return result
  }
  function cut(ray,endpoint,events){
    if(!(endpoint.range_m>0))return null
    if(!ray)throw Error('该方向没有可用的声线样本。')
    const points=[],times=[]
    for(let i=0;i<ray.points.length;i++){
      if(ray.points[i][0]>=endpoint.range_m||ray.times[i]>=endpoint.time_s)break
      points.push(ray.points[i]);times.push(ray.times[i])
    }
    points.push([endpoint.range_m,endpoint.depth_m])
    times.push(endpoint.time_s)
    return {angle:ray.angle,points,times,events,distance:endpoint.range_m,depth:endpoint.depth_m,time:endpoint.time_s,stop:endpoint.stop}
  }
  // The bare sound cast has no pressure, temperature, salinity or position.
  // Sample the same solver at shorter distances and always include the exact
  // events and terminal point from the full solve. Bound work for large casts.
  function samplePath(angle,end,events,solveAt){
    if(!(end.range_m>0))return null
    const steps=Math.min(144,Math.max(8,Math.floor(400000/(rows.length+(analysis.bed?.length||0)))))
    const ray={angle,points:[[0,analysis.source]],times:[0]}
    function append(x,z,t){
      if(x>ray.points.at(-1)[0]&&t>ray.times.at(-1)){
        ray.points.push([x,z]);ray.times.push(t)
      }
    }
    let start=0
    for(const e of [...events,{x:end.range_m,z:end.depth_m,time:end.time_s}]){
      const dx=e.x-start,n=Math.ceil(dx/end.range_m*steps)
      for(let j=1;j<n;j++){
        const p=solveAt(start+dx*j/n)
        if(p&&p.range_m<e.x&&p.time_s<e.time)append(p.range_m,p.depth_m,p.time_s)
      }
      append(e.x,e.z,e.time)
      start=e.x
    }
    return cut(ray,end,events)
  }
  if(id==='bottom'){
    const angle=ac.bedAngle
    const file=ac.bedMode==='file'
    let input
    if(file)input=importedAcousticBed.bed
    else{
      // A prescribed straight slope stays a single line when subdivided to
      // satisfy the kernel's 5 km maximum interval between known bed samples.
      const segments=Math.ceil(ac.bedRange/5000)
      input=Array.from({length:segments+1},(_,i)=>[ac.bedRange*i/segments,ac.bedStart+(ac.bedEnd-ac.bedStart)*i/segments])
    }
    const flat=input.flatMap(([x,z])=>[x,z??NaN])
    const minZ=sound?sound.minimum.z:ProfileEngine.defaults(station).source
    if(minZ>=12000)throw Error('最低声速层已达 12,000 m，超出可用海底水深。')
    const pair=solve('bottom',[samples,angle,flat],'请检查断面，起点水深必须大于最低声速层深度 '+fmt(minZ,2)+' m。')
    const bed=[]
    for(const [x,z] of input){
      if(z==null||(!bed.length?x!==0:x-bed.at(-1)[0]>5000+3e-16*x))break
      bed.push([x,z])
    }
    if(bed.length<2)throw Error('缺少连续海底断面。须从 0 m 开始，前两个水深有效且测点间距不超过 5 km。')
    const range=bed.at(-1)[0]
    analysis=profile({angle,range:Math.max(1,range),source:pair.source_m,water:12000})
    analysis.range=range
    analysis.bed=bed
    analysis.water=analysis.raw.water=bed[0][1]
    function sampleBottom(x,branch){
      // Truncate the measured bed at x without changing its slope. This
      // also permits surface sources and ranges below trace_channel's 1 m.
      let lo=0,hi=bed.length-1
      while(hi-lo>1){
        const m=(lo+hi)>>1
        if(bed[m][0]<x)lo=m
        else hi=m
      }
      const [a,b]=bed[lo],[c,d]=bed[hi]
      if(x-a<.001)return null
      const prefix=flat.slice(0,hi*2)
      prefix.push(x,b+(d-b)*(x-a)/(c-a))
      return solve('bottom',[samples,angle,prefix],'无法计算所选海底断面上的声线。')[branch]
    }
    const paths=[['上支',-angle,pair.upper],['下支',angle,pair.lower]]
    analysis.rays=paths.map(([,direction,end])=>{
      const events=['reflection','grazing','corner','turn'].includes(end.stop)?
        [{kind:end.stop,x:end.range_m,z:end.depth_m,time:end.time_s}]:[]
      if(sound)return samplePath(direction,end,events,x=>sampleBottom(x,direction<0?'upper':'lower'))
      return cut(analysis.rays.find(r=>r.angle===direction),end,events)
    }).filter(Boolean)
    Object.assign(analysis.raw,{stop:pair.lower.stop,distance:pair.lower.range_m,duration:pair.lower.time_s,branches:pair})
    put('声源深度',pair.source_m,'m')
    for(const [name,,r] of paths){
      put(name+'终点',stop[r.stop])
      put(name+'水平距离',r.range_m,'m')
      put(name+'深度',r.depth_m,'m')
      put(name+'传播时间',r.time_s,'s',5)
      if(r.incident_deg!=null)put(name+'入射角',r.incident_deg,'°',3)
      if(r.reflected_deg!=null)put(name+'反射角',r.reflected_deg,'°',3)
    }
    const lines=[{name:'海底',color:'#e9bc7a',points:bed.map(([x,z])=>[x/1000,z])}]
    for(const r of analysis.rays)lines.push({name:r.angle>0?'下支':'上支',points:r.points.map(([x,z])=>[x/1000,z])})
    plot('声线与海底交点','km','m',lines,{depth:true})
    download.bottom={angle_deg:angle,bed:input,...pair}
    source=(file?'本地断面':'假设线性斜坡')+' · 从最低采样声速层双向发射。各支到首次接触、折返或资料边界为止。'
    if(input.length!==bed.length)source+=' 海底资料在 '+fmt(range/1000,3)+' km 后中断。'
  }else if(id==='channel'){
    const water=ac.channelWater,range=ac.channelRange,angle=ac.channelAngle===0 ? .1 : ac.channelAngle
    analysis=profile({angle,source:ac.channelSource,water,range})
    if(analysis.source>=water)throw Error('平底水深须大于声源所在的观测层深度 '+fmt(analysis.source,2)+' m。')
    const path=solve('channel',[samples,analysis.raw.level,analysis.angle,water,range,ac.eventLimit],'该声源层与水深不支持声线计算。')
    const events=path.events.map(e=>({kind:e.type,x:e.range_m,z:e.depth_m,time:e.time_s}))
    const ray=sound?samplePath(angle,path,events,x=>x<1?null:
      solve('channel',[samples,analysis.raw.level,angle,water,x,ac.eventLimit],'无法计算所选声道的声线。')):
      cut(analysis.rays.find(r=>r.angle===analysis.angle),path,events)
    analysis.rays=ray?[ray]:[]
    const count=type=>events.filter(e=>e.kind===type).length
    Object.assign(analysis.raw,{stop:path.stop,duration:path.time_s,distance:path.range_m,turns:count('turn')})
    put('停止原因',stop[path.stop])
    put('声源所在层',path.source_m,'m')
    put('实际发射角',path.angle_deg,'°')
    put('水平距离',path.range_m/1000,'km',3)
    put('传播时长',path.time_s,'s',5)
    put('终点深度',path.depth_m,'m')
    put('水中折返',count('turn'),'次')
    put('海底反射',count('bottom'),'次')
    put('海面反射',count('surface'),'次')
    if(ray)plot('累计传播时间','km','s',[{name:'声程',points:ray.points.map(([x],i)=>[x/1000,ray.times[i]])}])
    if(events.length)extra=table(['事件','距离 km','深度 m','时间 s','入射 °','离开 °'],path.events.map(e=>[
      eventName[e.type],fmt(e.range_m/1000,3),fmt(e.depth_m),fmt(e.time_s,4),fmt(e.incident_deg),fmt(e.outgoing_deg)
    ]))
    download.channel={...path,event_limit:ac.eventLimit,target_range_m:range}
    source='按最近观测层发射，正角向下。海底为假设平面，声速资料未覆盖的深度不推算反射。'
  }else if(id==='coverage'){
    const water=ac.coverWater,range=ac.coverRange,src=ac.coverSource,receiver=ac.coverReceiver
    if(ac.fanMin>ac.fanMax)throw Error('发射角下限不能大于上限。')
    // Fifty equal subdivisions plus the requested receiver. Keep 1 mm clear of both boundaries.
    const depths=Array.from(new Set([.001,...Array.from({length:49},(_,i)=>water*(i+1)/50),water-.001,receiver])).sort((a,b)=>a-b)
    const args=[water,src,range,ac.coverSpeed,ac.fanMin,ac.fanMax,ac.coverReflections,ac.coverAbsorption,ac.surfaceLoss,ac.bottomLoss,ac.lossLimit]
    const receivers=solve('coverage',[args,depths],'请确认声源和接收器均在水中，离边界至少 1 mm。')
    const focus=receivers.find(r=>r.depth_m===receiver)
    analysis=profile({range,water})
    analysis.source=src
    analysis.receiver=receiver
    analysis.angle=0
    analysis.aperture=(ac.fanMax-ac.fanMin)/2
    analysis.rays=[]
    analysis.arrivals=focus.arrivals.map(a=>({
      image:a.image,angle:a.launch_deg,length:a.length_m,time:a.time_s,loss:a.loss_db,
      surfaceHits:a.surface_hits,bottomHits:a.bottom_hits,reflections:a.surface_hits+a.bottom_hits,
      contacts:a.contacts,points:[[0,src],...a.contacts.map(v=>[v.range_m,v.depth_m]),[range,receiver]],
      times:[0,...a.contacts.map(v=>v.time_s),a.time_s],
      accepted:ac.lossLimit<0||a.loss_db<=ac.lossLimit+1e-10
    }))
    const accepted=analysis.arrivals.filter(p=>p.accepted)
    const passed=receivers.filter(r=>r.coverage==='in_fan').length
    Object.assign(analysis.raw,{level:null,arrivalCount:analysis.arrivals.length,bestLoss:focus.best_loss_db,spread:focus.spread_s,
      absorption:ac.coverAbsorption,higherOrdersPossible:focus.higher_orders_possible,coverage:focus.coverage})
    put('当前接收层',coverageName[focus.coverage])
    put('合格路径',accepted.length+' / '+analysis.arrivals.length,'条')
    put('最小损失',focus.best_loss_db,'dB',3)
    put('首末时差',focus.spread_s==null?null:focus.spread_s*1000,'ms',4)
    put('合格深度',passed+' / '+receivers.length,'层')
    put('更高阶路径',focus.higher_orders_possible?'可能存在':'已排除')
    const depthSeries=(name,value)=>{
      const points=[]
      let disconnected=false
      for(const r of receivers){
        const v=value(r)
        if(Number.isFinite(v)){
          points.push(disconnected?[v,r.depth_m,true]:[v,r.depth_m])
          disconnected=false
        }else disconnected=true
      }
      return {name,points}
    }
    plot('各层最小路径损失','dB','m',[depthSeries('最小损失',r=>r.best_loss_db)],{depth:true,scatter:true})
    plot('各层接收路径数','条','m',[
      depthSeries('扇区内',r=>r.arrivals.length),
      depthSeries('符合条件',r=>r.arrivals.filter(a=>ac.lossLimit<0||a.loss_db<=ac.lossLimit+1e-10).length)
    ],{depth:true,scatter:true})
    plot('各层首末时差','ms','m',[depthSeries('时差',r=>r.spread_s==null?null:r.spread_s*1000)],{depth:true})
    extra=table(['深度 m','覆盖','路径数','最小损失 dB','时差 ms'],receivers.map(r=>[
      fmt(r.depth_m,3),coverageName[r.coverage],r.arrivals.length,fmt(r.best_loss_db,3),fmt(r.spread_s==null?null:r.spread_s*1000,3)
    ]))
    if(analysis.arrivals.length)extra+=table(['接收路径','到达 s','损失 dB','判定'],analysis.arrivals.map(r=>[
      r.image===0?'直达':(r.image<0?'先向上':'先向下')+' ×'+r.reflections,fmt(r.time,6),fmt(r.loss,3),r.accepted?'合格':'超限'
    ]))
    download.coverage={water_m:water,source_m:src,range_m:range,speed_m_s:ac.coverSpeed,receiver_m:receiver,
      min_deg:ac.fanMin,max_deg:ac.fanMax,reflections:ac.coverReflections,absorption_db_km:ac.coverAbsorption,
      surface_db:ac.surfaceLoss,bottom_db:ac.bottomLoss,limit_db:ac.lossLimit<0?null:ac.lossLimit,receivers}
    source='匀速平底模型，单径损失上限设为 −1 可关闭筛选。图中保留扇区内全部路径，覆盖判定逐径计算。'
  }
  if(sound){
    source='声速 CSV · 无地理定位。'+source
    if(!analysis.rays.length)source+=' 声源处缺少该方向的连续声速层。'
    download.soundRows=rows
    put('最低采样声速',sound.minimum.c,'m/s')
    put('声速层数',rows.length,'层',0)
  }
  return {metrics,charts,extra,download,source,analysis}
}
