// The 3D cutaway shows one background cast. The regional estimates always
// use the fixed January panel, regardless of the active import or camera.
const Regional=(()=>{
  const latitude=27*Math.PI/180
  const anchor=()=>ProfileEngine.profiles.find(p=>p.id==='6902746'&&!p.profile)
  const quantities={anomaly:['原位温度距平','°C'],t90:['原位温度','°C'],...fields,sigma:['位密度异常','kg/m³']}
  let options={start:2005,end:2014,from:2015,to:2024,pressure:100,field:'anomaly'}
  const capture=()=>({...options})
  let archive,pending,problem,request=0,cache,observer,layout,cursor
  async function prepare(o){
    pending??=ask('regional').catch(e=>{pending=null;throw e})
    archive=await pending
    RegionalStats.validate(archive.data,o)
    return {...o}
  }
  function set(o){
    ++request;options={...o}
  }
  async function start(){
    const seq=++request
    problem=''
    if(!archive){panel();calculate()}
    try{await prepare(options)}
    catch{problem='区域样本复核失败，请重新打开区域变化。'}
    if(topic!=='regional'||seq!==request)return
    globeYaw=0;globeLat=latitude;cameraTo(.18)
    panel();calculate()
  }
  function controls(){
    if(!archive)return ''
    const {data}=archive
    const years=Array.from({length:data.years[1]-data.years[0]+1},(_,i)=>data.years[0]+i)
    function period(title,a,b){
      const picks=[a,b].map((k,i)=>selectList('rg-'+k,years.map(y=>[y,y]),options[k],title+(i?'结束年份':'开始年份')))
      return '<div class="param">'+title+'<div class="rgYears">'+picks.join('<span>–</span>')+'</div></div>'
    }
    return '<section>'+heading('pin','北大西洋 · 每年一月')+
      '<div class="meta">20–30° N　70–50° W</div>'+
      dataMenu('rg-field','观测变量',RegionalStats.variables.map(k=>[k,quantities[k].join(' · ')]),options.field)+
      dataMenu('rg-pressure','标准压力层',data.pressures.map(p=>[p,p+' dbar']),options.pressure)+'</section>'+
      '<section>'+heading('tune','比较时段')+period('前期','start','end')+period('后期','from','to')+'</section>'
  }
  function bind(){
    if(!archive)return
    function constrain(){
      const o=options,[a,b]=archive.data.years
      for(const [k,lo,hi] of [['start',a,o.end],['end',o.start,o.from-1],['from',o.end+1,o.to],['to',o.from,b]]){
        for(const opt of el('rg-'+k).options)opt.disabled=+opt.value<lo||+opt.value>hi
      }
    }
    constrain()
    for(const k of Object.keys(options))el('rg-'+k).onchange=e=>{
      const o={...options,[k]:k==='field'?e.target.value:+e.target.value}
      RegionalStats.validate(archive.data,o)
      set(o);constrain();calculate()
    }
  }
  const number=(v,signed=false)=>Number.isFinite(v)?(signed&&v>0?'+':'')+v.toFixed(3):'—'
  const span=p=>p.start===p.end?String(p.start):p.start+'–'+p.end
  const measure=p=>p.used+'/'+(p.end-p.start+1)
  const side=(a,b)=>'<div class="row"><span>'+a+'</span><strong>'+b+'</strong></div>'
  function verification({years,delta},u){
    const {check,audit,data}=archive
    const {pressure,field}=options
    function replay(id){
      const values=audit.results[id].annual[pressure][field]
      return RegionalStats.compare(data,options,years.map((y,i)=>({...y,mean:values[i]}))).delta
    }
    const fmt=n=>n.toExponential(2)
    const max=(target,k)=>fmt(target?audit.results[target].maxAbsolute[k]:check.max_abs[check.fields.indexOf(k)])
    const targets=[[null,check.wasm?'JS + Wasm GC':'JS'],['npm','npm'],['moon-js','mooncakes · JS'],['moon-wasm-gc','mooncakes · Wasm GC'],['moon-native','mooncakes · Native']]
    return '<section class="rgStats">'+heading('chart','跨端复核')+
      '<div class="hint">后期减前期 · '+u+'</div>'+
      targets.map(([id,label])=>side(id?label+' '+audit.version:'本机复算 · '+label,number(id?replay(id):delta,true))).join('')+
      '<p class="hint">每端与 GSW-C 核对 '+audit.rows+' 层 · 7 项物性</p>'+
      '<details id="rgErrors"><summary>最大绝对误差</summary><div class="hint">保守温度 (°C) · 声速 (m/s)</div>'+
      targets.map(([id,label])=>side(label,max(id,'t')+' · '+max(id,'c'))).join('')+
      '<div class="hint">发布包离线复算物性，按所选时段汇总。七项误差随结果导出。</div></details></section>'
  }
  function results(){
    if(!archive)throw Error(problem||'正在复算区域样本…')
    const {data,climate,audit,check}=archive,{field,pressure}=options
    if(cache?.field!==field||cache?.pressure!==pressure)
      cache={field,pressure,years:RegionalStats.annual(data,pressure,field)}
    const compared=RegionalStats.compare(data,options,cache.years)
    const {early,late,delta,years}=compared
    const [label,u]=quantities[field],missing=[...early.missing,...late.missing]
    const metrics=[['后期减前期',number(delta,true),u],[span(early),number(early.mean),u],[span(late),number(late.mean),u],
      ['完整年份',measure(early)+' · '+measure(late),'']]
    const note=field==='anomaly'?'距平为原位温度减去同位置、同深度的 WOA23 一月气候值（1991–2020）。':''
    sourceText='Argo · '+data.casts.length+' 份一月剖面。每格每年最多两支浮标。'+note+
      '格内取平均，四格按面积加权，缺格则该年留空。时段内各完整年份等权。仅反映抽样变化，不能推断全年趋势。'
    const extra='<section class="rgStats">'+heading('pin','一月采样')+
      '<div id="rgSummary"></div><div id="rgCells"></div>'+side('所选时段缺年',missing.join(', ')||'无缺年')+
      '<details><summary>样本与站位</summary><div class="hint" id="rgSites"></div></details></section>'+verification(compared,u)
    const regional={...compared,field,pressure,label,u}
    return {metrics,charts:[],extra,regional,download:{params:capture(),terrainModel:null,
      regional:{field,unit:u,pressure_dbar:pressure,month:data.month,bounds:data.bounds,
        aggregation:'cell mean / spherical area / equal complete January years',early,late,delta,years,
        climate,check,audit,pressures:data.pressures,casts:data.casts}}}
  }
  function checks(){
    const {audit}=archive,r=result.regional
    return [audit.sample,audit.grid,audit.model,r.early,r.late,r.delta,r.years.map(y=>[y.mean,y.count,y.covered])]
  }
  function geometry(r){
    const {data}=archive
    const [w,s,e,n]=data.bounds
    const vec=(lon,lat)=>GeoFrame.normal({lon,lat},siteLon,siteLat)
    const latitudes=[s,(s+n)/2,n],longitudes=[w,(w+e)/2,e]
    const paths=[...latitudes.map(y=>Array.from({length:41},(_,k)=>vec(w+k*(e-w)/40,y))),
      ...longitudes.map(x=>Array.from({length:21},(_,k)=>vec(x,s+k*(n-s)/20)))]
    return {paths,points:data.casts.map(p=>vec(p.lon,p.lat)),years:r.years}
  }
  function globe(g,b,pin,dot){
    const point=([x,v,z])=>(matrix[2]*x+matrix[5]*v+matrix[8]*z)*(6.8+radius)>radius?
      projected(radius*x,radius*(v-1),radius*z):null
    b.beginPath()
    for(const line of g.paths){
      let prev=null
      for(const v of line){
        const p=point(v)
        if(p){if(prev)b.lineTo(...p);else b.moveTo(...p)}
        prev=p
      }
    }
    b.lineWidth=3.5;b.strokeStyle='#03172999';b.stroke()
    b.lineWidth=1.3;b.strokeStyle='#8cf5e9';b.stroke()
    for(const obs of g.years[cursor??Math.round(scene.pulse*(g.years.length-1))].observations){
      const p=point(g.points[obs.i])
      if(p){
        if(obs.value==null)dot(p,4,'#9aafc4')
        else pin(p,'#ffd582')
      }
    }
  }
  const color=(p,r)=>p===r.early?'#5ee2d5':'#ffcc81'
  function plot(r){
    const box=el('rgPlot'),w=box.clientWidth,h=box.clientHeight
    if(w<130||h<70)return
    const {years,early,late}=r
    const values=years.map(y=>y.mean).filter(Number.isFinite)
    if(!values.length)values.push(0)
    if(r.field==='anomaly')values.push(0)
    const hi=Math.max(...values),lo=Math.min(...values),range=hi-lo||.1
    const left=lo>=1000?66:52,top=13,bottom=h-44,step=(w-left-6)/years.length
    const x=i=>left+(i+.5)*step,y=a=>top+(hi+range*.05-a)/(range*1.1)*(bottom-top)
    const base=years[0].year
    const label=(x,y,s,pos='middle')=>'<text x="'+x+'" y="'+y+'" text-anchor="'+pos+'">'+s+'</text>'
    const line=(a,b,c,d,tone,dash=false)=>'<path d="M'+a+' '+b+'L'+c+' '+d+'" stroke="'+tone+'" '+(dash?'stroke-dasharray="5 4"':'')+'/>'
    let body=''
    for(const p of [early,late]){
      const a=x(p.start-base)-step/2,width=(p.end-p.start+1)*step,tone=color(p,r)
      body+='<rect x="'+a+'" y="3" width="'+width+'" height="'+(bottom+3)+'" fill="'+tone+'" opacity=".06"/>'
      if(Number.isFinite(p.mean))body+=line(a,y(p.mean),a+width,y(p.mean),tone,true)
    }
    const ticks=clamp(Math.floor((bottom-top)/33),1,5)
    for(let j=0;j<=ticks;j++){
      const val=hi-range*j/ticks,q=y(val)
      body+=line(left,q,w-6,q,'#a6cce427')+label(left-6,q+4,val.toFixed(range<1?3:2),'end')
    }
    if(lo<0&&hi>0)body+=line(left,y(0),w-6,y(0),'#88a3b4')
    let d=''
    const gap=step<24?5:step<42?3:step<60?2:1
    const maxN=Math.max(1,...years.map(yr=>yr.observations.length))
    for(const [i,yr] of years.entries()){
      const a=x(i),v=yr.mean
      const p=[early,late].find(p=>p.start<=yr.year&&yr.year<=p.end)
      const tone=p?color(p,r):'#92a9bd'
      if(Number.isFinite(v)){
        d+=(i&&Number.isFinite(years[i-1].mean)?'L':'M')+a+' '+y(v)
        body+='<circle cx="'+a+'" cy="'+y(v)+'" r="3.5" fill="'+tone+'"/>'
      }
      const b=Math.min(step*.58,20)
      body+='<rect x="'+(a-b/2)+'" y="'+(h-35)+'" width="'+b+'" height="15" fill="#27405a"/>'
      const height=15*yr.count/maxN
      body+='<rect x="'+(a-b/2)+'" y="'+(h-20-height)+'" width="'+b+'" height="'+height+'" fill="'+tone+'"/>'
      if((i%gap===0&&i+gap<=years.length-1)||i===years.length-1)
        body+=label(clamp(a,18,w-17),h-3,yr.year)
    }
    box.innerHTML='<svg width="100%" height="100%" aria-hidden="true"><path d="'+d+'" stroke="#adcce1" stroke-width="1.6" fill="none"/>'+
      body+label(left-6,h-23,'n / '+maxN,'end')+
      '<g id="rgCursor"><path d="M0 1V'+(h-18)+'" stroke="#e2f7ff" stroke-dasharray="2 3"/>'+
      '<circle r="5" stroke="#0b1928" stroke-width="2" fill="white"/></g></svg>'
    layout={x,y,left,step}
    position(cursor??Math.round(scene.pulse*(years.length-1)),r)
  }
  function position(i,r){
    if(!layout)return
    const g=el('rgCursor'),dot=g.lastElementChild,v=r.years[i].mean
    g.setAttribute('transform','translate('+layout.x(i)+',0)')
    dot.style.display=v==null?'none':''
    if(v!=null)dot.setAttribute('cy',layout.y(v))
  }
  function detach(){
    observer?.disconnect()
    observer=layout=cursor=null
  }
  function feature(r){
    const title=r.label+' · '+r.pressure+' dbar'
    el('showFeature').textContent='展开主图 · '+title
    el('feature').innerHTML='<div class="row"><h2>'+title+'</h2><span class="readout" id="readout"></span>'+
      '<button type="button" class="square" data-act="fold-chart" aria-label="收起主图" title="收起主图">'+ico('close')+'</button></div>'+
      '<div class="rgKey"><span>'+span(r.early)+'</span><span>'+span(r.late)+'</span>虚线为时段均值 · 柱高为有效站次</div>'+
      '<div id="rgPlot"></div>'
    const box=el('rgPlot')
    observer=new ResizeObserver(()=>plot(r));observer.observe(box)
    box.onclick=e=>{
      if(!layout)return
      const x=e.clientX-box.getBoundingClientRect().left
      const i=clamp(Math.floor((x-layout.left)/layout.step),0,r.years.length-1)
      el('scrub').value=Math.round(1000*i/(r.years.length-1))
      el('scrub').dispatchEvent(new Event('input'))
    }
    timeline(el('playLabel'),el('playValue'),scene.pulse,r)
  }
  function timeline(t,v,pulse,r){
    const i=Math.round(pulse*(r.years.length-1))
    if(cursor===i)return
    cursor=i
    const yr=r.years[i],unit=' '+r.u
    t.textContent='一月采样';v.textContent=yr.year+'-01'
    el('readout').textContent=yr.year+' · '+number(yr.mean)+unit
    el('rgSummary').innerHTML=side(yr.year+'-01',number(yr.mean)+unit)+
      side('有效站次',yr.count+' / '+yr.observations.length)+side('覆盖网格',yr.covered+' / '+yr.cells.length)+
      side('每十万平方千米站次',yr.per_100000_km2.toFixed(3))
    const names=['西南格','东南格','西北格','东北格']
    el('rgCells').innerHTML=[2,3,0,1].map(j=>{
      const c=yr.cells[j]
      return '<div><small>'+names[j]+' · n='+c.n+'</small><strong>'+number(c.mean)+'</strong></div>'
    }).join('')
    el('rgSites').innerHTML=yr.observations.map(({i,value})=>{
      const c=archive.data.casts[i]
      const l=c.levels[archive.data.pressures.indexOf(r.pressure)]
      const ref=r.field==='anomaly'&&l?'<br>原位温度 '+number(l.t90)+' · WOA23 '+number(l.normal)+' °C':''
      return '<div>'+names[c.cell]+' · '+c.wmo+' / '+c.cycle+' · '+number(value)+'<br>'+c.date+' · '+coords(c)+ref+'</div>'
    }).join('')
    position(i,r)
  }
  return {latitude,anchor,prepare,set,start,controls,bind,capture,results,checks,geometry,globe,feature,timeline,detach}
})()
