// Presentation only. All input records remain in download.records at full precision.
function seriesHint(type){
  const spectral='1 份 NDBC 非方向波谱 TXT，WPM 47 个频带，按 UTC 升序。'
  const daily='依次选 2 份 date,sst_c 日海温 CSV。先是连续 30 个完整自然年，再选同一地点后续研究期。'
  const text={
    waves:'1 份 NDBC 18 列标准气象表，或表头为 period_s,depth_m,height_m 的规则波 CSV。',
    'wave-events':'1 份 NDBC 18 列标准气象表，常规波高观测间隔不超过 30 分钟。',
    'wind-power':'1 份 NDBC 18 列标准气象表，读取 WSPD 风速列。',
    'wave-spectrum':spectral,'wave-power':spectral,
    tides:'依次选 CO-OPS 整点实测和连续整点预报 JSON。须同站、同基准面、GMT、米制，实测覆盖预报期及此前至少 28 天。',
    backtest:'选 1–8 个不同站的 CO-OPS 整点实测 JSON，每站至少 39 天，GMT、米制。',
    constituents:'选 1 份 CO-OPS 整点实测 JSON，覆盖至少 39 天，GMT、米制。',
    'tide-selection':'选 1 份 CO-OPS 整点实测 JSON，覆盖至少 95 天，GMT、米制。',
    enso:'依次选 CPC ONI v6 和 RONI v6 两份历史表 HTML，按中心月配对。',
    heat:'依次选 NOAA 全球海盆年表 TXT，先 0–700 m，再 0–2,000 m。请核对文件顺序。',
    'marine-extremes':daily,'marine-heatwaves':daily,'sst-trend':daily
  }[type]
  return text?text+' 使用解压后的 UTF-8 文件，每份最多 8 MiB。':''
}

function seriesOptions(output){
  if(!output?.rows?.length)return null
  const {type,rows}=output,h=rows[0]
  let label='分析范围',items=[]
  if(type==='backtest'){
    label='潮位站'
    items=[['all','所有潮位站'],...h.stations.map(s=>[s.station,s.station])]
  }else if(type==='heat'){
    label='海区'
    items=[['world','全球'],['north','北半球'],['south','南半球']]
  }else if(type==='marine-extremes'){
    label='事件类型'
    items=[['all','热浪与冷事件'],['heat','热浪'],['cold','冷事件']]
  }else if(type==='sst-trend'){
    label='时间尺度'
    items=[['annual','逐年'],['seasonal','逐季'],['monthly','逐月']]
  }else if(type==='constituents'){
    label='比较方式'
    items=[['weekly','逐周误差'],['calendar','公历月份'],['terms','全期分潮振幅']]
  }else if(type==='tide-selection'){
    label='检验时段'
    items=[['all','所有窗口'],...[1,2,3,4].map(i=>[String(i),'预测第 '+i+' 周'])]
  }else if(type==='enso'){
    items=[['all','全部季节'],['different','分类不同的季节']]
  }else if(rows[1]?.utc && rows.length>240){
    label='图表时段'
    const months=new Set()
    for(let i=1;i<rows.length;i++)months.add(rows[i].utc.slice(0,7))
    if(months.size>1)items=[['all','完整时段'],...Array.from(months,m=>[m,m])]
  }
  if(items.length<2)return null
  return {label,value:items.find(([key])=>key===output.group)?.[0]??items[0][0],items}
}

function seriesResults(output){
  const rows=output?.rows||[],type=output?.type
  const metrics=[],charts=[],download={type,records:rows}
  const out={metrics,charts,extra:'',download}
  if(!rows.length){
    sourceText='选择本地潮位、海浪或气候记录，查看时间序列及统计结果。'
    metrics.push(['时序文件','未导入',''])
    return out
  }
  const title=formats.find(([key])=>key===type)?.[1]||type
  const opts=seriesOptions(output)
  const group=opts?.value??'all'
  const h=rows[0]
  const filtered=opts?.label==='图表时段'&&group!=='all'
  const data=filtered?rows.filter(r=>r.utc?.startsWith(group)):rows.slice(1)
  download.group=group
  const valid=Number.isFinite, f=(n,d=3)=>fmt(n,d), n=v=>valid(v)?v.toLocaleString('en-US'):'—'
  const put=(label,value,u='',d=3)=>metrics.push([label,typeof value==='string'?value:f(value,d),u])
  const counts=(label,a,b,u='')=>put(label,n(a)+' / '+n(b),u)
  const note=s=>{out.extra+='<section><p class="hint">'+esc(s)+'</p></section>'}
  const grid=(caption,header,list,render,limit=50)=>{
    if(!list?.length)return
    const text=caption+(list.length>limit?' · 前 '+limit+' / '+n(list.length)+' 条':'')
    out.extra+=table(header,list.slice(0,limit).map(render)).replace('<section>',()=>'<section><h3>'+esc(text)+'</h3>')
  }
  const stamp=s=>Date.parse(s.length===10?s+'T00:00Z':s.replace(' ','T')+'Z')/60000
  const utc=(x,days=false)=>new Date(Math.round(x)*60000).toISOString().slice(0,days?10:16).replace('T',' ')
  const minus=(x,y)=>valid(x)&&valid(y)?x-y:null
  const inHours=(x,hours)=>stamp(x)+60*hours
  const stampAt=(x,hours)=>utc(inHours(x,hours))
  const mm=(v)=>String(v).padStart(2,'0')
  const month=x=>Math.floor(Math.round(x)/12)+'-'+mm(Math.round(x)%12+1)
  const monthAxis={xUnit:'年月',xFmt:month,xTick:x=>month(x)}
  const yearAxis={xUnit:'年',xFmt:v=>Math.round(v)+' 年',xTick:x=>Math.round(x)}
  const discrete=xUnit=>({xUnit,xFmt:x=>Math.round(x)+' '+xUnit,xTick:x=>Math.round(x)})
  const clock=(values,days=false)=>{
    const span=values.length?values.at(-1)-values[0]:0
    return {xUnit:days?'日期':'UTC',xFmt:x=>utc(x,days),xTick:x=>{
      const s=utc(x)
      return span<=1440&&!days?s.slice(11):span>180*1440?s.slice(0,7):s.slice(5,10)
    }}
  }
  const ord=(_,i)=>i+1
  let reduced=false
  // Keep real extrema in each bucket and the first/last observations. A
  // discontinuity anywhere between retained samples breaks the plotted line.
  function compact(points){
    if(points.length<=1300)return points
    reduced=true
    const chosen=[0],last=points.length-1,step=Math.ceil((last-1)/640)
    for(let i=1;i<last;i+=step){
      const end=Math.min(i+step,last)
      let lo=i,hi=i
      for(let j=i+1;j<end;j++){
        if(points[j][1]<points[lo][1])lo=j
        if(points[j][1]>points[hi][1])hi=j
      }
      chosen.push(Math.min(lo,hi))
      if(lo!==hi)chosen.push(Math.max(lo,hi))
    }
    chosen.push(last)
    return chosen.map((j,i)=>{
      for(let k=chosen[i-1]+1;k<j;k++)if(points[k][2])return [points[j][0],points[j][1],true]
      return points[j]
    })
  }
  // cols = [legend, key or accessor, optional color]. x is an ordered vector.
  function plot(name,yUnit,list,x,cols,axis,config={}){
    const series=[]
    for(const [i,[name,get,color]] of cols.entries()){
      const points=[]
      let missing=false,prev
      for(let j=0;j<list.length;j++){
        const r=list[j],v=typeof get==='string'?r[get]:get(r,j)
        if(!valid(v)||!valid(x[j])){missing=!config.interleaved;continue}
        const breakBefore=config.dots||missing||(config.step&&x[j]-prev>config.step)
        points.push(breakBefore?[x[j],v,true]:[x[j],v])
        prev=x[j];missing=false
      }
      if(points.length)series.push({name,color:color||colors[i%colors.length],points:compact(points)})
    }
    if(!series.length)return
    const scatter=!!config.dots||series.some(s=>s.points.length>3&&s.points.every((p,i)=>!i||p[2]))
    const broken=series.some(s=>s.points.some(p=>p[2]))
    // Turn off the area under discontinuous paths without changing X interpolation.
    charts.push({title:name,yUnit,series,...axis,scatter,...(broken?{gap:Number.MAX_SAFE_INTEGER}:{})})
  }
  const regular=type==='waves'&&h.source==='regular'
  const hot=colors[1],cool=colors[2]
  const fullPeriod=filtered?' 指标按全期统计，曲线显示 '+group+'。':''
  const status=k=>({ok:'有效',no_fit:'拟合失败',unscored:'未评分',training_coverage:'训练不足',validation_coverage:'验证不足',fit_failed:'拟合失败',validation_failed:'验证失败',ready:'已选型',refit_failed:'重拟合失败',test_coverage:'检验不足',test_failed:'检验失败',no_model:'无可用模型'})[k]||'—'
  const sectionName=type==='marine-extremes'?{heat:'热浪',cold:'冷事件'}:{}
  let description=''
  if(regular){
    const x=data.map(ord),axis=discrete('组')
    put('规则波算例',n(h.count),'组')
    put('平均能流',h.mean_flux_w_m,'W/m')
    const regimes={shallow:'浅水',intermediate:'过渡水深',deep:'深水'}
    for(const [key,label] of Object.entries(regimes))put(label,n(data.filter(r=>r.regime===key).length),'组')
    plot('单位波峰宽度能流','W/m',data,x,[['能流','flux_w_m']],axis)
    plot('相速与群速','m/s',data,x,[['相速','phase_m_s'],['群速','group_m_s']],axis)
    plot('波长与水深','m',data,x,[['波长','wavelength_m'],['水深','depth_m']],axis)
    plot('平均波能密度','J/m²',data,x,[['波能','energy_j_m2']],axis)
    grid('规则波算例',['组','周期 s','水深 m','波高 m','波长 m','水深区'],data,(r,i)=>[i+1,f(r.period_s),f(r.depth_m),f(r.height_m),f(r.wavelength_m),regimes[r.regime]])
    description='横轴按 CSV 输入顺序排列。各组分别求解有限水深线性色散关系。'
  }else if(['waves','wave-spectrum','wave-power','wind-power','tides'].includes(type)){
    const x=data.map(r=>stamp(r.utc)),axis=clock(x)
    // Some NDBC standard weather records report wind more often than waves.
    // Keep the wave channel at its own cadence, preserving longer gaps.
    function draw(name,unit,cols,step,dots=false){plot(name,unit,data,x,cols,axis,{step:type==='waves'?60:step,dots,interleaved:type==='waves'})}
    if(type==='waves'){
      counts('有效波高记录',h.wvht_m.count,h.count)
      put('平均有效波高',h.wvht_m.mean,'m')
      put('最高有效波高',h.wvht_m.max,'m')
      put('有效波向',n(h.mwd_count),'条')
      draw('有效波高','m',[['有效波高','wvht_m']],0)
      draw('波浪周期','s',[['主导周期','dpd_s'],['平均周期','apd_s']],0)
      draw('主波来向','°',[['真北方位角','mwd_deg',cool]],0,true)
      grid('全期统计',['指标','有效数','均值','峰值','峰值时刻 UTC'],[['波高 m',h.wvht_m],['主周期 s',h.dpd_s],['平均周期 s',h.apd_s]],([t,v])=>[t,n(v.count),f(v.mean),f(v.max),v.max_utc||'—'])
      description='NDBC 标准气象表，波向以真北为 0°，顺时针计。'
    }else if(type==='wave-spectrum'){
      counts('完整波谱',h.complete,h.records)
      put('平均谱波高',h.mean_hm0_m,'m')
      put('最高谱波高',h.max_hm0_m,'m')
      const tied=rows.filter(r=>r.metrics?.peaks_hz?.length>1)
      put('并列谱峰',n(tied.length),'条')
      const m=k=>r=>r.metrics?.[k]
      draw('谱有效波高','m',[['Hm₀',m('hm0_m')]],0)
      draw('谱周期','s',[['平均 Tm01',m('tm01_s')],['过零 Tm02',m('tm02_s')],['峰值 Tp',m('tp_s'),cool]],0)
      draw('唯一峰值频率','Hz',[['峰频',m('peak_hz')]],0,true)
      for(const [k,u,name] of [['m0_m2','m²','零阶'],['m1_m2_hz','m²·Hz','一阶'],['m2_m2_hz2','m²·Hz²','二阶']])
        draw(name+'谱矩',u,[[name+'谱矩',m(k)]],0)
      grid('并列谱峰',['UTC','峰频 Hz'],filtered?tied.filter(r=>r.utc.startsWith(group)):tied,r=>[r.utc,r.metrics.peaks_hz.map(x=>f(x,4)).join(' / ')],12)
      description='NDBC WPM 非方向谱，忽略 0.02 Hz 噪声带。并列峰不指定唯一峰值周期。'
    }else if(type==='wind-power'||type==='wave-power'){
      const wind=type==='wind-power',u=wind?'W/m²':'kW/m',scale=wind?1:1000
      const converted=v=>valid(v)?v/scale:null
      counts('有效记录',h.valid,h.records)
      put('平均值',converted(h.mean),u)
      put('最大值',converted(h.max),u)
      put('缺测',n(h.records-h.valid),'条')
      draw(wind?'风功率密度':'深水波浪能流',u,[[wind?'风功率密度':'单位波峰能流',r=>converted(r.power)]],0)
      const months=new Map()
      for(const r of data){
        if(!valid(r.power))continue
        const key=r.utc.slice(0,7),v=months.get(key)||{month:key,sum:0,count:0,max:-Infinity}
        v.sum+=r.power;v.count++;v.max=Math.max(v.max,r.power);months.set(key,v)
      }
      const monthly=Array.from(months.values())
      if(monthly.length>1)plot('月均值与峰值',u,monthly,monthly.map(r=>+r.month.slice(0,4)*12+(+r.month.slice(5))-1),[['月平均',r=>converted(r.sum/r.count)],['月峰值',r=>converted(r.max)]],monthAxis,{step:1})
      grid('逐月统计 · '+u,['年月','有效数','平均','峰值'],monthly,r=>[r.month,n(r.count),f(converted(r.sum/r.count)),f(converted(r.max))])
      description=wind?'按观测高度风速和空气密度 1.225 kg/m³ 估算。':'按深水群速求单位波峰能流，导出原值为 W/m。'
      description+=' 样本等权，未计入设备转换效率。'
    }else{
      const rr=h.residual
      put('潮位站',h.station)
      counts('检验小时',h.evaluated,h.predictions,'h')
      put('模型 RMSE',h.model.rmse_m,'m',4)
      put('官方 RMSE',h.official.rmse_m,'m',4)
      put('训练时长',n(h.training),'h')
      put('训练剔除',n(h.excluded_training),'h')
      draw('实测与预报潮位','m',[['实测','observed_m'],['七分潮','model_m'],['官方','official_m']],60)
      draw('余水位','m',[['七分潮','model_residual_m',hot],['官方','official_residual_m',cool]],60)
      const models=[['七分潮','model'],['官方','official']]
      grid('预报误差 · m',['预报','偏差','MAE','RMSE','最大绝对误差'],models,([t,k])=>[t,...['bias_m','mae_m','rmse_m','max_abs_m'].map(key=>f(h[k][key],4))])
      grid('余水位 · m',['预报','均值','标准差','最低','最高','相邻点对'],models,([t,k])=>[t,...['mean_m','std_m','min_m','max_m'].map(key=>f(rr[k][key],4)),rr[k].hourly_pairs])
      grid('余水位变化',['预报','最低 UTC','最高 UTC','最大小时变化 m','起始 UTC','结束 UTC'],models,([t,k])=>{
        const r=rr[k],q=r.max_hourly_change
        return [t,r.min_utc,r.max_utc,f(q?.change_m,4),q?.from_utc||'—',q?.to_utc||'—']
      })
      description='余水位为实测减预报，偏差按预报减实测计算。仅用于历史检验。'
    }
    const peak=h.max_utc||h.wvht_m?.max_utc
    if(peak)description+=' 全期峰值 '+peak+' UTC。'
    if(filtered&&!charts.length)note(group+' 没有可绘制的观测值。')
    description+=fullPeriod
  }else if(type==='wave-events'){
    put('第 95 百分位',h.threshold_m,'m')
    put('波浪事件',n(h.event_count),'次')
    counts('达标 / 有效',h.qualifying_count,h.valid_count,'条')
    put('事件峰值',h.peak_m,'m')
    put('最长跨度',h.longest?.span_min,'min')
    const x=data.map(r=>stamp(r.start_utc)),axis=clock(x)
    plot('事件最高波高','m',data,x,[['最高波高','peak_m',hot]],axis,{dots:true})
    plot('达标观测跨度','h',data,x,[['持续跨度',r=>r.span_min/60]],axis,{dots:true})
    grid('波浪事件 · UTC',['开始','结束','跨度 min','达标点','峰值 m','峰值时刻'],data,r=>[r.start_utc,r.end_utc,r.span_min,r.samples,f(r.peak_m),r.peak_utc],100)
    description='按事件起始时刻显示。相邻达标观测超过 30 分钟即分段，单点跨度为 0。'
  }else if(type==='backtest'){
    const stations=h.stations.filter(s=>group==='all'||group===s.station)
    const weeks=data.filter(s=>group==='all'||group===s.station)
    const sum=k=>stations.reduce((s,r)=>s+r[k],0)
    put('潮位站',stations.length,'站')
    counts('评分周数',sum('scored_weeks'),sum('weeks'),'周')
    put('检验时长',n(sum('evaluated')),'h')
    put('未满整周',n(sum('tail_hours')),'h')
    const times=weeks.map(r=>inHours(r.epoch_utc,r.test_offset_hours)).sort((a,b)=>a-b)
    const axis=clock(times)
    for(const [key,label,u] of [['rmse_m','逐周 RMSE','m'],['mae_m','平均绝对误差','m'],['bias_m','预报偏差','m'],['holdout','留出观测','h']]){
      const lines=[]
      for(const [i,s] of stations.entries()){
        const records=weeks.filter(w=>w.station===s.station)
        const count=charts.length
        plot(label,u,records,records.map(w=>inHours(w.epoch_utc,w.test_offset_hours)),[[s.station,w=>key==='holdout'?w.holdout:w.errors?.[key],colors[i%colors.length]]],axis,{step:7*1440})
        if(charts.length>count)lines.push(...charts.pop().series)
      }
      if(lines.length)charts.push({title:label,yUnit:u,series:lines,...axis})
    }
    grid('各站误差 · m',['站号','评分周','有效 h','偏差','MAE','RMSE','尾段 h'],stations,r=>[r.station,r.scored_weeks+'/'+r.weeks,n(r.evaluated),f(r.errors?.bias_m),f(r.errors?.mae_m),f(r.errors?.rmse_m),r.tail_hours])
    grid('每周检验',['站号','开始 UTC','训练 h','检验 h','RMSE m','状态'],weeks,r=>[r.station,stampAt(r.epoch_utc,r.test_offset_hours),r.training,r.holdout,f(r.errors?.rmse_m),status(r.status)],100)
    description='每站用此前 32 天拟合，按接下来 7 天检验。各站分开统计，缺测保留时间间隔。'
  }else if(type==='constituents'){
    put('潮位站',h.station)
    counts('评分周数',h.scored_weeks,h.weeks,'周')
    put('配对时长',n(h.paired.hours),'h')
    put('七分潮 RMSE',h.paired.rmse7_m,'m',4)
    put('十二分潮 RMSE',h.paired.rmse12_m,'m',4)
    const terms=h.full_fit||[]
    if(group==='terms'){
      const term=x=>terms[Math.round(x)-1]?.term||''
      plot('分潮振幅','m',terms,terms.map(ord),[['振幅','amplitude_m']],{xUnit:'分潮',xFmt:term,xTick:term},{dots:true})
      if(!terms.length)note('该站全期分潮拟合未通过。')
      grid('全期拟合',['分潮','振幅 m'],terms,r=>[r.term,f(r.amplitude_m,5)])
    }else{
      const monthly=group==='calendar',list=monthly?h.months:data
      const x=list.map(r=>monthly?r.month:inHours(h.epoch_utc,r.test_offset_hours))
      const axis=monthly?discrete('月'):clock(x)
      plot('配对 RMSE','m',list,x,[['七分潮',r=>r.paired.rmse7_m],['十二分潮',r=>r.paired.rmse12_m]],axis)
      plot('配对观测时长','h',list,x,[['时长',r=>r.paired.hours]],axis)
      grid('共同观测样本',['月份 / 开始 UTC','时长 h','7 项 RMSE m','12 项 RMSE m','差值 m'],list,r=>[monthly?r.month+' 月':stampAt(h.epoch_utc,r.test_offset_hours),r.paired.hours,f(r.paired.rmse7_m,4),f(r.paired.rmse12_m,4),f(minus(r.paired.rmse12_m,r.paired.rmse7_m),5)])
    }
    description='按两种模型均有预测的有效整点比较。差值为十二分潮减七分潮。全期振幅不参与回测。'
  }else if(type==='tide-selection'){
    const lead=group==='all'?null:h.leads.find(r=>r.lead_week===+group)
    const score=lead||h
    put('潮位站',h.station)
    put('所选 7 / 12 分潮',h.selected7+' / '+h.selected12,'窗')
    put('未选型',h.unselected,'窗')
    put('切换模型',h.switches,'次')
    put('评分周数',score.scored_weeks,'周')
    put('检验 RMSE',score.errors?.rmse_m,'m',4)
    const list=lead?data.flatMap(r=>r.weeks.filter(w=>w.lead_week===+group)):data
    const x=list.map(r=>inHours(h.epoch_utc,lead?r.test_offset_hours:r.start_offset_hours))
    const axis=clock(x)
    plot(lead?'第 '+group+' 周预报误差':'逐窗预报误差','m',list,x,[['RMSE',r=>r.errors?.rmse_m],['MAE',r=>r.errors?.mae_m],['偏差',r=>r.errors?.bias_m]],axis)
    if(!lead){
      plot('验证周 RMSE','m',data,x,[['七分潮','validation_rmse7_m'],['十二分潮','validation_rmse12_m']],axis)
      plot('选中分潮数','项',data,x,[['分潮','selected_terms']],axis,{dots:true})
    }
    grid('留出周误差 · m',['第几周','有效 h','偏差','MAE','RMSE','最大绝对误差'],h.leads,r=>[r.lead_week,r.errors?.hours??0,f(r.errors?.bias_m),f(r.errors?.mae_m),f(r.errors?.rmse_m),f(r.errors?.max_abs_m)])
    grid(lead?'留出周检验':'选型与检验',['起始 UTC',lead?'观测 h':'分潮数','检验 h','RMSE m','状态'],list,(r,i)=>[utc(x[i]),lead?r.observed:r.selected_terms??'—',r.errors?.hours??0,f(r.errors?.rmse_m,4),status(r.model_status||r.status)])
    description='前 60 天拟合，随后 7 天选型。重拟合后连续检验 4 周，偏差为预报减实测。'
  }else if(type==='enso'){
    put('中心月',h.start+' 至 '+h.end)
    counts('分类相同',h.same,h.count,'季')
    put('分类不同',h.different,'季')
    const mismatches=data.filter(r=>r.oni_phase!==r.roni_phase)
    const list=group==='different'?mismatches:data
    const x=list.map(r=>+r.center_month.slice(0,4)*12+(+r.center_month.slice(5))-1)
    const phase={warm:'暖',cold:'冷',unmarked:'未标记'}
    plot('海温指数','°C',list,x,[['ONI','oni_c',hot],['RONI','roni_c',cool]],monthAxis,{dots:group!=='all',step:1})
    plot('ONI 与 RONI 之差','°C',list,x,[['ONI − RONI',r=>r.oni_c-r.roni_c]],monthAxis,{dots:group!=='all',step:1})
    grid('全期分类',['指数','暖季','冷季','未标记','暖段','冷段'],['oni','roni'],key=>[key.toUpperCase(),h[key].warm,h[key].cold,h[key].unmarked,h[key].warm_episodes,h[key].cold_episodes])
    grid('分类不同的季节',['中心月','季节','ONI °C','RONI °C','ONI','RONI'],mismatches,r=>[r.center_month,r.season,f(r.oni_c,1),f(r.roni_c,1),phase[r.oni_phase],phase[r.roni_phase]],180)
    description='按三个月滑动季的中心月对齐。连续至少 5 季达到 +0.5 °C 或 −0.5 °C 阈值才标记冷暖段。'
  }else if(type==='heat'){
    const label=opts.items.find(([k])=>k===group)[1],layers=h.layers
    const same=layers[0].common
    put('共同年份',same.start+'–'+same.end)
    for(const r of layers)put('0–'+r.bottom_m+' m 趋势',r.common[group].slope_zj_year,'ZJ/年')
    const points=key=>layers.map((r,i)=>({name:'0–'+r.bottom_m+' m',color:colors[i],points:data.filter(v=>v.bottom_m===r.bottom_m&&valid(v[key])).map(v=>[v.year,v[key]])})).filter(r=>r.points.length)
    for(const [caption,key] of [['热含量异常','_zj'],['标准误','_se_zj']]){
      const series=points(group+key)
      if(series.length)charts.push({title:label+caption,yUnit:'ZJ',...yearAxis,series})
    }
    grid(label+'趋势',['水层 m','时段','首末差 ZJ','趋势 ZJ/年'],layers.flatMap(r=>[r.all,r.common].map(w=>[r.bottom_m,w])),([m,w])=>['0–'+m,w.start+'–'+w.end,f(w[group].change_zj),f(w[group].slope_zj_year,4)])
    description='上方趋势按共同年份等权拟合，曲线覆盖各层全部年份。两层深度范围重叠，不能相加。'
  }else if(type==='marine-heatwaves'||type==='marine-extremes'){
    const extremes=type==='marine-extremes'
    const events=data.filter(r=>group==='all'||r.tail===group).sort((a,b)=>a.start.localeCompare(b.start))
    const x=events.map(r=>stamp(r.start)),axis=clock(x,true)
    const full='基准期 '+h.baseline_start.slice(0,4)+'–'+h.baseline_end.slice(0,4)+'，研究期 '+h.start+' 至 '+h.end+'。'
    if(extremes){
      const years=h.annual.map(r=>r.year)
      const tails=group==='all'?['heat','cold']:[group]
      const fields=key=>tails.map(t=>[sectionName[t],r=>r[t][key],t==='heat'?hot:cool])
      for(const tail of tails)put(sectionName[tail],n(h[tail+'_events']),'次')
      put('有效观测',n(h.annual.reduce((s,r)=>s+r.valid_days,0)),'日')
      put('缺测',n(h.annual.reduce((s,r)=>s+r.missing_days,0)),'日')
      plot('年度事件天数','日',h.annual,years,fields('event_days'),yearAxis)
      plot('年度新增事件','次',h.annual,years,fields('starts'),yearAxis)
      for(const tail of tails){
        const caption=sectionName[tail]
        const list=events.filter(r=>r.tail===tail)
        if(list.length)plot(caption+'分级天数','日',h.annual,years,['Ⅰ','Ⅱ','Ⅲ','Ⅳ'].map((a,i)=>[a+' 级',r=>r[tail].category_days[i]]),yearAxis)
        grid(caption+'年度分布',['年','有效日','缺测日','事件日','Ⅰ / Ⅱ / Ⅲ / Ⅳ','未分级','间隔日'],h.annual,r=>[r.year,r.valid_days,r.missing_days,r[tail].event_days,r[tail].category_days.join(' / '),r[tail].ungraded_days,r[tail].bridge_days])
      }
      description=full+' 热浪、冷事件分别按第 90、10 百分位识别，异常相对逐日气候均值。'
    }else{
      put('热浪',h.event_count,'次')
      put('事件天数',n(h.event_days),'日')
      put('超阈值日',n(h.above_days),'日')
      put('最长事件',h.longest_days,'日')
      put('最大异常',h.peak_anomaly_c,'°C')
      put('平均异常',h.mean_anomaly_c,'°C')
      put('有效 / 缺测',n(h.valid_days)+' / '+n(h.missing_days),'日')
      description=full+' 超过第 90 百分位连续 5 天计入热浪，可合并不超过 2 天的有效观测间隔。'
    }
    if(events.length){
      plot('事件峰值异常','°C',events,x,[['峰值异常','peak_anomaly_c',group==='cold'?cool:hot]],axis,{dots:true})
      plot('持续时间与超阈值天数','日',events,x,[['持续时间','duration_days'],['超阈值日',r=>r.above_days??r.threshold_days]],axis,{dots:true})
      plot('累计异常','°C·日',events,x,[['累计异常','cumulative_c_days']],axis,{dots:true})
      grid('事件明细',[extremes?'事件':'平均异常 °C','起始','结束','日数','峰值日','峰值 °C','累计 °C·日',...(extremes?['最高等级']:[])],events,r=>[
        extremes?sectionName[r.tail]:f(r.mean_anomaly_c),r.start,r.end,r.duration_days,r.peak_date,f(r.peak_anomaly_c),f(r.cumulative_c_days),...(extremes?[['—','Ⅰ','Ⅱ','Ⅲ','Ⅳ'][r.max_category??0]]:[])
      ],100)
    }else note('没有符合条件的事件。')
  }else if(type==='sst-trend'){
    const labels=h.seasons
    const years=data.map(r=>r.year)
    put('有效年度',h.annual_c.years,'年')
    put('平均年异常',h.annual_c.mean,'°C')
    put('年温度趋势',h.annual_c.per_decade,'°C/十年')
    put('热浪天数趋势',h.heat_days.per_decade,'日/十年')
    put('冷事件趋势',h.cold_days.per_decade,'日/十年')
    if(group==='monthly'){
      const list=data.flatMap(r=>r.monthly_days.map((d,i)=>({m:12*r.year+i,d,v:r.monthly_c[i]})))
      plot('月均海温异常','°C',list,list.map(r=>r.m),[['月均异常','v']],monthAxis)
      plot('月度有效观测','日',list,list.map(r=>r.m),[['观测日','d']],monthAxis)
    }else if(group==='seasonal'){
      plot('季均海温异常','°C',data,years,labels.map((name,i)=>[name,r=>r.seasonal_c[i]]),yearAxis)
    }else{
      plot('年均海温异常','°C',data,years,[['年均异常','anomaly_c']],yearAxis)
      plot('年度事件天数','日',data,years,[['热浪','heat_days',hot],['冷事件','cold_days',cool]],yearAxis)
      plot('年度有效观测','日',data,years,[['观测日','valid_days']],yearAxis)
    }
    grid('温度异常趋势',['时段','有效年数','起止年','均值 °C','°C/十年'],[h.annual_c,...h.seasonal_c],(r,i)=>[i===0?'全年':labels[i-1],r.years,r.years?r.first_year+'–'+r.last_year:'—',f(r.mean),f(r.per_decade)])
    grid('年度事件',['年','有效日','热浪日','冷事件日'],data,r=>[r.year,r.valid_days,f(r.heat_days,0),f(r.cold_days,0)])
    description='基准期 '+h.baseline_start.slice(0,4)+'–'+h.baseline_end.slice(0,4)+'。月有效观测须达 80%，仅完整年统计事件天数，趋势至少需要 3 个有效年份。'
  }
  if(!charts.length&&!out.extra)note('这组记录没有可绘制的有效值。')
  sourceText=title+' · '+description+(reduced?' 长曲线保留分段极值，导出含全部原始记录。':'')
  return out
}
