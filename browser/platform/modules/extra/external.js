// Offline file adapters. Parsing and numerical checks stay in the existing MoonBit kernels.
;(function(){
  'use strict'
  const formats=[
    ['ext-currents','洋流网格 · JSON','currents',1,1,1048576,
      '一份流场 JSON，包含 west、south、dx、dy、nx、ny、periodic、times_s 和 cells。按时间、纬度、经度递增排列，流速填 [东向, 北向]（m/s），缺测填 null。',flow],
    ['ext-optics','叶绿素与 Kd490 · 月序列','chlorophyll',2,2,1048576,
      '依次选择叶绿素与 Kd490 两份文本。从 1 月起，37–2400 个逗号分隔的月值，缺月填 NA。也支持同点逐月 ERDDAP CSV。',optical],
    ['ext-ice','极地海冰 · NSIDC 月表','seaice',1,24,262144,
      '选择 1–24 份 NSIDC 海冰指数 v4 月表 CSV，每份对应一个半球、一个月份，组合不能重复。',ice],
    ['ext-levels','全球海平面 · CSV','sealevel',1,1,8388608,
      '一份 NOAA LSA 全球去周年信号表或 decimal_year,gmsl_mm 两列 CSV。参考年至少有一年覆盖全年 12 个等分时段。',levels]
  ]
  const stores=new Map(),tickets=new Map()
  const sourceDef={key:'externalSource',label:'数据来源',value:'local',options:[['local','导入文件'],['builtin','内置数据']]}
  const menu=(key,label,options,value=options[0][0])=>({key,label,options,value})
  const range=(key,label,unit,min,max,step,value)=>min===max?
    menu(key,label,[[min,min+' '+unit]]):{key,label,unit,min,max,step,value}
  const field=(label,v,unit='',digits=2)=>[label,Number.isFinite(v)?String(+v.toFixed(digits)):'—',unit]
  const curve=(name,points)=>({name,points:points.filter(pair=>pair.every(Number.isFinite))})
  const chart=(title,xUnit,yUnit,series,gap)=>({title,xUnit,yUnit,series:series.filter(s=>s.points.length),gap})
  const refs=(first,last)=>first+'–'+last
  function compute(name,args,message){
    let value
    try{value=JSON.parse(Extra[name](...args))}catch{}
    if(!Array.isArray(value)||!value.length)throw Error(message)
    return value
  }
  function usableCharts(charts){
    const valid=charts.filter(c=>c.series.length>0)
    if(!valid.length)throw Error('所选范围缺少有效读数。')
    return valid
  }
  async function readExternal(config,files){
    const [,,,min,max,bytes,hint,parse]=config
    const list=Array.from(files)
    if(list.length<min||list.length>max)throw Error(hint)
    for(const f of list){
      if(!f.size||f.size>bytes)throw Error('文件不能为空，每份至多 '+bytes/1024+' KiB。')
    }
    const texts=await Promise.all(list.map(async f=>{
      let raw
      try{raw=new TextDecoder('utf-8',{fatal:true}).decode(await f.arrayBuffer())}
      catch{throw Error('请使用 UTF-8 文本。')}
      if(!raw.trim())throw Error(hint)
      return raw.trim()
    }))
    const kit=parse(texts)
    const defaults=Object.fromEntries(kit.params.map(d=>[d.key,d.value]))
    return {...kit,files:list,names:list.map(f=>f.name),defaults,seen:new WeakSet()}
  }
  function trialRun(kit,values){
    const trial=kit.calc(values)
    if(!trial.charts?.[0]?.series?.[0]?.points?.length)throw Error('该文件没有可用的观测值。')
  }
  async function loadExternal(type,files){
    const config=formats.find(x=>x[0]===type)
    if(!config)throw Error('未知文件类型。')
    const id=config[2],ticket=Symbol()
    tickets.set(id,ticket)
    const kit=await readExternal(config,files)
    if(tickets.get(id)!==ticket)throw Error('已由更新的导入取代。')
    trialRun(kit,kit.defaults)
    stores.set(id,kit)
    return id
  }
  function accepted(d,x){
    if(d.options)return d.options.some(([v])=>v===x)
    if(!Number.isFinite(x)||x<d.min||x>d.max)return false
    // A wet-cell centre or initial timestamp need not lie on the slider grid.
    if(x===d.value)return true
    const steps=(x-d.min)/d.step
    if(Number.isInteger(d.min)&&Number.isInteger(d.step))return Number.isInteger(steps)
    const snapped=d.min+Math.round(steps)*d.step
    return Math.abs(x-snapped)<=16*Number.EPSILON*Math.max(1,Math.abs(x),Math.abs(d.min))
  }
  const externalExperiment={
    capture(id,values){
      const kit=stores.get(id)
      if(!kit||values?.externalSource!=='local')return null
      const params=Object.fromEntries(kit.params.map(d=>[d.key,values[d.key]]))
      return {files:kit.files.slice(),params}
    },
    async prepare(id,params,files){
      const config=formats.find(x=>x[2]===id)
      if(!config||!params||typeof params!=='object'||Array.isArray(params))throw Error('invalid')
      const kit=await readExternal(config,files)
      if(Object.keys(params).length!==kit.params.length)throw Error('invalid')
      const values={}
      for(const d of kit.params){
        if(!Object.hasOwn(params,d.key)||!accepted(d,params[d.key]))throw Error('invalid')
        values[d.key]=params[d.key]
      }
      trialRun(kit,values)
      return {id,kit,values}
    },
    apply({id,kit,values}){
      const prior=stores.get(id)
      const defaults=labs.find(l=>l.id===id).params.map(d=>[d.key,d.value])
      const active={...Object.fromEntries(defaults),externalSource:'local',...values}
      kit.seen.add(active)
      tickets.delete(id)
      stores.set(id,kit)
      return {values:active,undo(){
        if(stores.get(id)!==kit)return
        if(prior)stores.set(id,prior)
        else stores.delete(id)
      }}
    }
  }
  function externalLab(topic,defaultLab,params){
    const k=stores.get(topic)
    if(!k||!defaultLab)return null
    if(!k.seen.has(params)){
      // A replacement may drop optional controls such as the release time.
      for(const key in params)if(/^ext[A-Z]/.test(key)&&!defaultLab.params.some(def=>def.key===key))delete params[key]
      Object.assign(params,k.defaults,{externalSource:'local'})
      k.seen.add(params)
    }
    const view={...defaultLab,params:[sourceDef,...defaultLab.params,...k.params],
      visibleParams(v,profile){
        return [sourceDef,...(v.externalSource==='local'?k.params:
          defaultLab.visibleParams?.(v,profile)??defaultLab.params)]
      },
      calc(v,...args){
        if(v.externalSource!=='local')return defaultLab.calc(v,...args)
        const r=k.calc(v)
        r.source=k.names.slice(0,2).join(' · ')+(k.names.length>2?' 等 '+k.names.length+' 份':'')+'。'+r.source
        r.download={...r.download,externalFiles:k.names}
        return r
      }
    }
    return view
  }

  function localTrack(lonLat){
    // Azimuthal equidistant coordinates about the release point, in kilometres.
    const rad=Math.PI/180
    const [l0,p0]=lonLat[0],s=Math.sin(p0*rad),c=Math.cos(p0*rad)
    return lonLat.map(([l,p],i)=>{
      if(!i)return [0,0]
      const dl=(l-l0)*rad,u=Math.cos(p*rad),v=Math.sin(p*rad)
      const e=u*Math.sin(dl),n=c*v-s*u*Math.cos(dl)
      const length=Math.hypot(e,n)
      const scale=length?6371*Math.atan2(length,s*v+c*u*Math.cos(dl))/length:0
      return [e*scale,n*scale]
    })
  }

  function flow([text]){
    const bad='流场 JSON 需要 west、south、dx、dy、nx、ny、periodic、times_s 和 cells，请核对网格尺寸及流速。'
    let g
    try{g=JSON.parse(text)}catch{throw Error(bad)}
    // Validate with the actual engine before using arbitrary input as control bounds.
    compute('currents',[text,0,0,0,1,0,0,42,1],bad)
    const {west,south,nx,ny,dx,dy,cells,times_s:t}=g
    const wrap=x=>x>=-180&&x<=180?x:((x+180)%360+360)%360-180
    const left=wrap(west),right=left+dx*(g.periodic?nx:nx-1)
    const southEnd=Math.max(-89.5,south),northEnd=Math.min(89.5,south+dy*(ny-1))
    if(southEnd>northEnd)throw Error('轨迹积分限于南北纬 89.5° 之间。')
    // Prefer a wet cell with all four velocity samples at both ends of the first time step.
    let origin=null,best=Infinity
    const area=nx*ny
    for(let f=0;f<t.length;f++){
      for(let y=0;y<ny;y++)for(let x=0;x<nx;x++){
        const i=f*area+y*nx+x
        if(!cells[i])continue
        const square=x<nx-1&&y<ny-1&&[0,1,nx,nx+1].every(k=>
          cells[i+k]&&(t.length===1||cells[i+area+k]))
        const center=(i,n)=>square&&i<=(n-1)/2&&i+1>=(n-1)/2?(n-1)/2:i+(square ? .5 : 0)
        const a=center(x,nx),b=center(y,ny)
        const lat=south+b*dy
        if(Math.abs(lat)>89.5)continue
        const score=(square?0:3)+Math.abs(a/(nx-1)-.5)+Math.abs(b/(ny-1)-.5)
        if(score<best){origin=[left+a*dx,lat,t[f]];best=score}
      }
      if(best<3)break
    }
    if(!origin)throw Error('网格内没有可用的起漂位置。')
    const duration=t.at(-1)-t[0]
    let interval=86400
    for(let i=1;i<t.length;i++)interval=Math.min(interval,t[i]-t[i-1])
    if(interval<.001)throw Error('相邻时刻的间隔需至少为 0.001 秒。')
    const dtMax=interval
    const cellMetres=111195*Math.min(dy,dx*Math.cos(origin[1]*Math.PI/180))
    const dt=Math.min(600,dtMax,duration?(t.at(-1)-origin[2])/24:600,cellMetres/60)
    const step=dt>=1?1:.001
    const safeDt=Math.min(dtMax,Math.max(step,Math.floor(dt/step)*step))
    const params=[
      range('extLon','起漂经度','°E',left,right,(right-left)/(40*nx),origin[0]),
      range('extLat','起漂纬度','°N',southEnd,northEnd,(northEnd-southEnd)/(40*ny),origin[1]),
      ...(duration?[range('extTime','起漂时刻','s',t[0],t.at(-1),duration/1000,origin[2])]:[]),
      range('extDt','步长','s',Math.min(step,dtMax),dtMax,step,safeDt),
      range('extSteps','积分步数','步',0,512,1,24),
      range('extN','粒子数','个',1,16,1,4),
      range('extDiff','水平扩散','m²/s',0,1000,1,2),
      range('extSeed','随机种子','',0,9999,1,42)
    ]
    return {params,calc(v){
      const args=[text,wrap(v.extLon),v.extLat,duration?v.extTime:t[0],v.extDt,v.extSteps,v.extDiff,v.extSeed,v.extN]
      const [header,...tracks]=compute('currents',args,'请核对起漂点、时间与步长。')
      const paths=tracks.map(r=>localTrack(r.lon_lat))
      const count=status=>tracks.filter(r=>r.status===status).length
      const n=count('complete'), gaps=count('no_data'),limits=count('step_limit')
      const info=(gaps?' '+gaps+' 条轨迹遇到缺测或越界。':'')+(limits?' '+limits+' 条轨迹超过步长限制，请缩短步长。':'')
      const lines=paths.map((points,i)=>curve('粒子 '+(i+1),points))
      return {
        source:'以起漂点为原点，向东、向北为正。'+info,
        tracks:paths,
        metrics:[field('完整轨迹',n,'条'),field('起点东向流速',header.velocity_m_s?.[0],'m/s',3),
          field('起点北向流速',header.velocity_m_s?.[1],'m/s',3),field('首条位移',Math.hypot(...paths[0].at(-1)),'km',4)],
        charts:[{...chart('粒子轨迹','向东 km','向北 km',lines),xy:true,noKey:paths.length>5},
          {...chart('距起漂点','h','km',paths.map((p,j)=>curve('粒子 '+(j+1),p.map((q,i)=>[i*header.dt_s/3600,Math.hypot(...q)])))),noKey:paths.length>5}],
        download:{current:header,particles:tracks}
      }
    }}
  }
  function optical(files){
    const bad='需要两份逐月数值，先叶绿素后 Kd490，从 1 月起，缺失月份用 NA 占位。'
    function parse(input){
      const [header,units,...rows]=input.split(/\r?\n/)
      if(!header.startsWith('time,'))return {seq:input.split(',').map(x=>x.trim())}
      const kind=header.split(',')[3]
      if(!['chlorophyll','k490'].includes(kind)||header!=='time,latitude,longitude,'+kind||
        units!=='UTC,degrees_north,degrees_east,'+(kind==='chlorophyll'?'mg m-3':'m-1'))throw Error('请核对水色 CSV 的字段和单位。')
      const data={kind,seq:[]}
      for(const row of rows){
        const parts=row.split(',').map(x=>x.trim()),[date,lat,lon,v]=parts
        if(parts.length!==4||!/^\d{4}-\d{2}-\d{2}T/.test(date)||!lat||!lon||!(Math.abs(+lat)<=90&&Math.abs(+lon)<=360))throw Error(bad)
        data.year??=+date.slice(0,4)
        data.point??=[+lat,+lon]
        if(+date.slice(0,4)!==data.year+Math.floor(data.seq.length/12)||+date.slice(5,7)!==1+data.seq.length%12||
          +lat!==data.point[0]||+lon!==data.point[1])throw Error('请使用同一格点从 1 月开始的连续月序列。')
        data.seq.push(v==='NaN'||v===''?'NA':v)
      }
      return data
    }
    let [a,b]=files.map(parse)
    if(a.kind||b.kind){
      if(a.kind==='k490')[a,b]=[b,a]
      if(a.kind!=='chlorophyll'||b.kind!=='k490'||a.year!==b.year||a.point?.join()!==b.point?.join())
        throw Error('水色产品应使用相同的起始年份和经纬度。')
    }
    const n=a.seq.length
    if(n!==b.seq.length||n<37||n>2400||[...a.seq,...b.seq].some(s=>!s||(s!=='NA'&&!Number.isFinite(Number(s)))))throw Error(bad)
    const chl=a.seq.join(','),kd=b.seq.join(','),maxYears=Math.min(100,Math.floor((n-1)/12))
    const params=[
      ...(a.year?[]:[range('extYear','起始年','年',1800,3000,1,2000)]),
      range('extRef','基准年数','年',3,maxYears,1,Math.min(maxYears,10)),
      range('extFactor','异常阈值','倍',1.1,10,.1,2),
      range('extDepth','光照深度','m',0,100,1,10),
      range('extBed','水柱下界','m',100,12000,10,100)
    ]
    return {params,calc(v){
      const start=a.year??v.extYear
      const rows=compute('optics',[chl,kd,start,v.extRef,v.extFactor,v.extBed,v.extDepth],bad)
      const flags=rows.filter(r=>r.elevated!=null)
      const points=(name,fn)=>curve(name,rows.map((r,i)=>[r.year+(r.month-1)/12,fn(r,i)]))
      const series=(title,unit,...lines)=>chart(title,'年',unit,lines,.084)
      const depths=rows.filter(r=>r.light?.one_percent_m!=null).map(r=>r.light.one_percent_m)
      const validLight=rows.filter(r=>r.light)
      return {
        source:(a.year?'':'无年份标记，首月按所选起始年 1 月计算。')+'基准期 '+refs(start,start+v.extRef-1)+'。按单波长均匀衰减计算，浓度异常仅供复核。',
        metrics:[field('可判定月份',flags.length,'月'),field('异常月份',flags.filter(r=>r.elevated).length,'月'),
          field('平均透光率',validLight.length?100*validLight.reduce((sum,r)=>sum+r.light.fraction,0)/validLight.length:null,'%',2),
          field('达到 1% 光照',depths.length,'月')],
        charts:usableCharts([
          series('叶绿素 a','mg/m³',points('浓度',(_,i)=>Number(a.seq[i])),points('同月中位数',r=>r.median_mg_m3)),
          series('相对同月中位数','倍',points('浓度倍数',r=>r.fold),points('阈值',r=>r.fold==null?null:v.extFactor)),
          series(v.extDepth+' m 透光率','%',points('490 nm',r=>r.light?100*r.light.fraction:null)),
          series('1% 光照深度','m',points('490 nm',r=>r.light?.one_percent_m))
        ]),
        download:{opticalSite:a.point??null,monthlyOptics:rows.map((r,i)=>({...r,
          chl_mg_m3:a.seq[i]==='NA'?null:Number(a.seq[i]),kd_m_inv:b.seq[i]==='NA'?null:Number(b.seq[i])}))}
      }
    }}
  }
  function refParams(min,max,first,last){
    return [range('extFirst','参考起年','年',min,max,1,first),range('extLast','参考末年','年',min,max,1,last)]
  }
  function timeOrder(v){
    if(v.extFirst>v.extLast)throw Error('参考起年不能晚于末年。')
  }
  function ice(texts){
    const bad='请核对 NSIDC 月表的表头、月份和半球，同一半球同月份仅导入一次。'
    const [summary]=compute('ice',[texts,1981,2010],bad)
    const groups=summary.periods
    const labels=groups.flatMap((p,i)=>['extent','area'].filter(k=>p[k].valid_years).map(k=>
      [i+'/'+k,(p.region==='N'?'北极':'南极')+' · '+p.month+' 月 · '+(k==='area'?'面积':'范围')]))
    if(!labels.length)throw Error('月表没有有效的海冰范围或面积。')
    const lo=Math.min(...groups.map(g=>g.start_year)),hi=Math.max(...groups.map(g=>g.end_year))
    const params=[menu('extField','海冰指标',labels),
      ...refParams(lo,hi,lo<=1981&&hi>=2010?1981:lo,lo<=1981&&hi>=2010?2010:hi)]
    return {params,calc(v){
      timeOrder(v)
      const [head,...rows]=compute('ice',[texts,v.extFirst,v.extLast],bad)
      const [group,key]=v.extField.split('/'), item=head.periods[+group]
      const metric=item[key],samples=rows.filter(r=>r.region===item.region&&r.month===item.month)
      const series=(name,k)=>curve(name,samples.map(r=>[r.year,r[key+k]]))
      const label=key==='extent'?'海冰范围':'海冰面积'
      const first=metric.baseline_mkm2
      return {
        source:'NSIDC v4 月表，参考期 '+refs(v.extFirst,v.extLast)+'。'+(first==null?'有效年份不足 80%，不计算距平。':''),
        metrics:[field('有效年份',metric.valid_years,'年'),field('参考均值',first,'百万 km²'),
          field('趋势',metric.trend_mkm2_per_decade,'百万 km²/十年',3),field('相对趋势',metric.trend_pct_per_decade,'%/十年')],
        charts:usableCharts([
          chart(item.month+' 月'+label,'年','百万 km²',[series(label,'_mkm2')],1.1),
          chart('相对参考期变化','年','%',[series('距平','_anomaly_pct')],1.1)
        ]),download:{iceSummary:head,iceSeries:samples}
      }
    }}
  }

  function levels([text]){
    // The engine requires all twelve equal-year bins of every reference year.
    const masks=new Map()
    for(const line of text.split(/\r?\n/)){
      if(line.length>1024)throw Error('请核对海平面文件的换行与列数。')
      const [stamp,...values]=line.split(','),t=Number(stamp),year=Math.floor(t)
      if(year>=1800&&year<=3000&&values.some(x=>x.trim()&&Number.isFinite(+x))){
        masks.set(year,(masks.get(year)||0)|(1<<(Math.floor(t*12)-year*12)))
      }
    }
    const complete=Array.from(masks.keys()).filter(y=>masks.get(y)===4095)
    if(!complete.length)throw Error('请选择至少覆盖一个完整年份的海平面序列。')
    let first=complete[0],last=first,begin=first
    for(const y of complete){
      if(!masks.has(y-1)||masks.get(y-1)!==4095)begin=y
      if(y-begin>last-first){first=begin;last=y}
    }
    if(first<=1993&&last>=2012){first=1993;last=2012}
    const params=refParams(complete[0],complete.at(-1),first,last)
    const lsa=text.includes('#title = mean sea level anomaly global ocean')
    return {params,calc(v){
      timeOrder(v)
      const [r,...rows]=compute('levels',[text,v.extFirst,v.extLast],'请核对海平面数据格式，参考期内每年均需覆盖 12 个等分时段。')
      const valid=rows.filter(row=>row.anomaly_mm!=null)
      const delta=valid.flatMap((row,i)=>i&&row.year===valid[i-1].year+1?
        [[row.year,row.anomaly_mm-valid[i-1].anomaly_mm]]:[])
      return {
        source:'参考期 '+refs(v.extFirst,v.extLast)+'。仅统计完整年度。'+(lsa?' Altimetry data are provided by the NOAA Laboratory for Satellite Altimetry.':''),
        metrics:[field('完整年度',r.complete_years,'年'),field('首末变化',r.change_mm,'mm'),
          field('线性趋势',r.linear_mm_per_year,'mm/年',3),field('拟合加速度',r.quadratic_acceleration_mm_per_year2,'mm/年²',3)],
        charts:usableCharts([
          chart('海平面距平','年','mm',[curve('年均值',valid.map(q=>[q.year,q.anomaly_mm]))],1.1),
          chart('年际变化','年','mm',[curve('比上年',delta)],1.1)
        ]),download:{seaLevelSummary:r,seaLevelSeries:rows}
      }
    }}
  }
  Object.assign(globalThis,{
    externalFormats:formats.map(([type,name])=>[type,name]),
    externalHint:type=>formats.find(row=>row[0]===type)?.[6]||'',
    loadExternal,externalLab,externalExperiment
  })
})();
