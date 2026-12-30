const OceanPath=(()=>{
  let state=null,sequence=0,timer
  const defaults={atlantic:[1000,3],pair:[1000,3],arctic:[200,0],indian:[300,0],slope:[100,5,8000]}
  const initial=()=>({surveyLine:'atlantic',fileOrder:''})
  const active=()=>topic==='propagation'&&state?.data===currentData?state:null
  const current=()=>active()?.env
  const maxRange=e=>Math.ceil(e.km*1000)
  const limits=e=>[Math.ceil(e.coverage[0][0][0]),Math.floor(Math.min(e.bed[0][1]-.01,e.coverage[0].at(-1)[1]))]
  function settings(e,o){
    const [lo,hi]=limits(e)
    if(hi<lo)throw Error('声源位置没有连续水层。')
    const [z,angle,range]=defaults[o.surveyLine]||defaults.atlantic
    let source=clamp(z,lo,hi)
    if(!e.coverage[0].some(([a,b])=>source>=a&&source<=b)){
      const [a,b]=e.coverage[0].find(([a,b])=>Math.ceil(a)<=Math.min(b,hi))||[]
      if(a==null)throw Error('声源位置没有连续水层。')
      source=Math.round((Math.ceil(a)+Math.min(hi,Math.floor(b)))/2)
    }
    return {...o,source,angle,range:range||maxRange(e)}
  }
  async function water(o,data,files){
    const slope=o.surveyLine==='slope'
    const inputs={surveyLine:slope?'arctic':o.surveyLine,fileOrder:o.fileOrder,depths:'10,50,100,200,300,700',
      studyLevels:'no',bearing:'42',raySet:'10,1000,2'}
    if(inputs.surveyLine==='custom'&&(data.localCast||data.localIndex))throw Error('文件核验与联合分析需要原始 NetCDF 文件。')
    if(inputs.surveyLine==='custom'&&(!/^[0-9, ]{1,512}$/.test(o.fileOrder)||o.fileOrder.split(',').some(v=>!v.trim())))
      throw Error('请按顺序选择 2–32 份不同的观测文件。')
    if(remoteTables&&inputs.surveyLine!=='custom'){
      const {line,origins}=await ask('pathInput',{preset:inputs.surveyLine})
      return PathWater.setup(line,origins,slope)
    }
    const job=await computeStudy('transect',inputs,'run',files,data.builtin===true)
    return PathWater.setup(Transect.model(job),job.origins,slope)
  }
  async function solve(data,env,options){
    const {source,angle,range}=options,[lo,hi]=limits(env)
    if(!Number.isInteger(source)||source<lo||source>hi||!Number.isFinite(angle)||Math.abs(angle)>15||
      !Number.isInteger(range)||range<100||range>maxRange(env))throw Error('请核对声源深度、角度和距离。')
    const output=await ask('propagate',{input:{casts:env.columns,bed:env.bed,slope:env.slope,source,angle,
      range:Math.min(range,env.km*1000)}})
    return {data,env,options,output}
  }
  async function prepare(o,data,files){
    return solve(data,await water(o,data,files),o)
  }
  function set(v){
    ++sequence;clearTimeout(timer);state=v
  }
  function focus(e){
    globeYaw=0;globeLat=e.sites[0].lat*Math.PI/180
    cameraTo(clamp(.27-.06*Math.log2(Math.max(.16,e.km/300)),.12,.286))
  }
  async function open(o){
    const data=currentData
    set({options:o,data})
    const key=sequence
    panel();calculate()
    try{
      const e=await water(o,data)
      if(key!==sequence||!active())return
      const done=await solve(data,e,settings(e,o))
      if(key!==sequence||!active())return
      state=done;scene.pulse=0;focus(e)
    }catch(err){
      if(key!==sequence||!active())return
      state.error=showDataError(err)
    }
    panel();calculate()
  }
  function start(){
    if(!current()||!state.output)return open(active()?.options||initial())
    focus(state.env)
    panel();calculate()
  }
  function controls(){
    const v=active()?.options||initial(),e=current()
    let html='<section>'+Transect.controls(v,true)+'</section>'
    if(e){
      const [lo,hi]=limits(e)
      const defs=[numbers('source','声源深度','m',lo,hi,1),numbers('angle','发射角','°',-15,15,.1),
        numbers('range','传播距离','m',100,maxRange(e),1)]
      html+='<section>'+heading('sound','声线追踪')+defs.map(d=>param(d,v[d.key])).join('')+
        '<div class="meta">正角向下 · 首站发射</div></section>'
    }
    return html
  }
  function bind(){
    el('surveyLine').onchange=e=>open({surveyLine:e.target.value,fileOrder:e.target.value==='custom'?(currentData.builtin?'2,10':'1,2'):''})
    const order=el('fileOrder')
    if(order){
      order.onkeydown=e=>{if(e.key==='Enter')order.blur()}
      order.onchange=()=>open({surveyLine:'custom',fileOrder:order.value.trim().replaceAll('，',',')})
    }
    if(!current())return
    for(const k of ['source','angle','range']){
      const node=el('p-'+k)
      setSlider(node)
      const display=()=>{if(k==='range'&&+node.value===maxRange(current()))el('v-range').textContent=fmt(current().km*1000,2)+' m'}
      display()
      node.oninput=()=>{
        setSlider(node);el('v-'+k).textContent=fmt(+node.value,4)+unit(k==='angle'?'°':'m');display()
        const {data,env,options}=state,v={...options,[k]:+node.value}
        set({data,env,options:v})
        const key=sequence
        // Coalesce drags. A superseded worker response must not change the
        // visible chart, nor allow an old result to be saved with new inputs.
        exportData=null
        el('readings').setAttribute('aria-busy','true')
        el('source').textContent='正在追踪声线…'
        timer=setTimeout(async()=>{
          let done
          try{done=await solve(data,env,v)}
          catch(err){done={data,env,options:v,error:showDataError(err)}}
          if(key!==sequence||!active())return
          state=done;scene.pulse=0;calculate()
        },40)
      }
    }
  }
  function capture(){
    if(!active()?.output||el('fileOrder')&&el('fileOrder').value.trim().replaceAll('，',',')!==state.options.fileOrder)
      throw Error('notReady')
    return {...state.options}
  }
  function checks(){
    const {env,output}=state
    return [env.origins,env.models,env.bed.reduce((s,[,z],i)=>s+z*(i+1),0),
      output.variable.audit,output.reference?.audit,output.comparison]
  }
  const reason={range:'已达目标距离',coverage:'超出观测水层',gap:'遇到缺层',invalid:'声源或边界无效',
    land:'遇到陆地或海岸',turn:'声线不再向前',limit:'达到积分上限'}
  const stat=(name,n,u,d=3)=>[name,n==null?'—':fmt(n,d),n==null?'':u]
  function results(){
    if(!active()?.output)throw Error(active()?.error||'正在追踪声线…')
    const {env,options,output}=state,{variable:a,reference:b,comparison:d}=output
    const {models,bed,origins,sites,coverage,slope}=env
    const range=Math.min(options.range,env.km*1000)
    const coarse=models.some(m=>m.coarse)
    sourceText=(slope?'首站声速剖面保持不变，向正东追踪。':'Argo 温盐经 TEOS-10 换算声速，站间线性插值。')+
      (coarse?'部分海床采用 ETOPO1 粗网格，近岸不确定性大。':'海床来自 ETOPO 2022，按折线反射。')+
      '缺测即停。二维模拟，不含传播损失。'
    const baseline=slope?'平底对照':'首站对照'
    const title=slope?'陆坡声线':'沿程声线'
    const metrics=[stat('目标距离',range/1000,'km'),stat('单程用时',a.stop==='range'?a.times.at(-1):null,'s',6),
      stat('到达深度',a.stop==='range'?a.points.at(-1)[1]:null,'m',2),stat('按 1500 m/s 测距偏差',d.constant_1500_bias_m,'m',2)]
    const last=(name,r)=>'<h3>'+name+'</h3><div class="'+(r.stop==='range'?'meta':'lineWarn')+'">'+reason[r.stop]+'</div>'+
      metricsHTML([...(r===a&&a.stop==='range'?[]:[stat('终点距离',r.points.at(-1)?.[0]/1000||0,'km'),stat('终点深度',r.points.at(-1)?.[1],'m',2),
        stat('累计时间',r.times.at(-1),'s',6)]),stat('声程',r.length,'m',2)])+
      (r.events.length?table(['反射','km','m','s'],r.events.slice(0,20).map(e=>[e.kind==='bottom'?'海床':'海面',fmt(e.x/1000,3),fmt(e.z,2),fmt(e.time,4)]))+
        (r.events.length>20?'<small>仅显示前 20 次反射，导出保留全部。</small>':''):'')
    const audit=(name,r)=>'<div class="meta">'+name+'</div>'+table(['步长 m','s','m'],r.audit.map(v=>[v.step_m,
      v.stop==='range'?fmt(v.time_s,8):'—',v.stop==='range'?fmt(v.z_m,5):'—']))+
      (r.fine_delta?metricsHTML([stat('末两次时差',r.fine_delta.time_ms,'ms',7),stat('末两次深度差',r.fine_delta.depth_m,'m',6)]):
        '<p class="lineWarn">未全部到达或反射序列不同，无法比较。</p>')
    const stations=slope?sites.slice(0,1):sites
    const extra='<section><h3>声线所在水层</h3><div id="rayWater" class="metrics"></div></section>'+
      '<section class="pathStats">'+last(title,a)+(b?last(baseline,b)+
      '<h3>模拟减对照</h3>'+metricsHTML([stat('单程时差',d.time_delta_s==null?null:1000*d.time_delta_s,'ms'),stat('深度差',d.depth_delta_m,'m'),
        stat('按对照等效声速测距偏差',d.reference_speed_bias_m,'m',2)])+
      '<p class="hint">同角度、同目标距离，终点深度可能不同。偏差为估算距离减目标距离。</p>':'')+'</section>'+
      '<section><details class="pathStats"><summary>步长收敛</summary>'+audit(title,a)+(b?audit(baseline,b):'')+
      '<p class="hint">步长为水平上限。时差和深度差只反映数值变化。</p></details></section>'+
      '<section><h3>声速场来源</h3>'+stations.map(s=>'<div class="lineLeg">'+esc(s.wmo)+' · '+fmt(s.distance_km,2)+' km<div class="meta">'+
        s.date+' UTC<br>'+coords(s)+'<br>'+s.spans.map(([a,b])=>fmt(a,1)+'–'+fmt(b,1)).join(' / ')+' m</div></div>').join('')+'</section>'
    const download={params:{...options,range},terrainModel:{models,range_depth_m:bed},propagation:{...output,
      reference_model:slope?'flat at source depth of seabed':'first cast, same relief',model:slope?'uniform-east':'range-dependent',radius_m:6371000,origins,stations,common_depth_intervals_m:coverage,
      units:{points:'surface range m, depth m',times:'s',speeds:'m/s',length:'m',angle:'degrees positive down',source:'m',range:'m'}}}
    return {metrics,charts:[],propagation:env,download,extra}
  }
  return {capture,prepare,checks,results,bind,controls,current,start,set,backup:()=>state}
})()
