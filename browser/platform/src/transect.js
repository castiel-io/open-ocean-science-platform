// A station is identified by its original file position, never by the
// position in the filtered list of displayable profiles.
const Transect=(()=>{
  const cache=new WeakMap(),finite=Number.isFinite
  const presets={
    atlantic:['北大西洋 · 三站',['6902746','6902757','6902771']],
    pair:['北大西洋 · 双站',['6902746','6902757']],
    arctic:['北冰洋 · 双站',['6904086','6904087']],
    indian:['南印度洋 · 有缺层',['5904676','5904679']]
  }
  const presetOrders=Object.fromEntries(Object.entries(presets).map(([key,[,ids]])=>
    [key,ids.map(w=>'D'+w+'_001.nc')]))
  const variables=[['t','ct_c','保守温度','°C'],['s','sa_g_kg','绝对盐度','g/kg'],
    ['rho','rho_kg_m3','原位密度','kg/m³'],['sigma','sigma0_kg_m3','位密度异常','kg/m³'],['c','speed_m_s','声速','m/s']]
  const reasons={complete:'完整',coverage:'层位缺测',latitude:'纬度不适用',same_float:'同一浮标',
    estimated_time:'时间质控',time_separation:'时差超过 24 h',distance:'站距超出 1–500 km',
    no_data:'无有效层',time_span:'全线时差超过 24 h',repeated_float:'有重复浮标',incomplete:'区段不完整'}
  const methods={sample:'原层',linear:'线性插值',gap:'缺层',outside:'超出范围',no_data:'无有效层'}
  const source=l=>methods[l.method]+(l.source_levels.length?' · '+l.source_levels.join('–'):'')
  const id=r=>[r.wmo,r.cycle,r.direction,r.profile].join('/')
  const label=s=>s.wmo+' / '+s.cycle+(s.direction==='D'?' ↓':'')
  function controls(v,acoustic=false){
    const line=v.surveyLine||'atlantic'
    const menu=Object.entries(presets).map(([k,[title]])=>[k,title])
    if(acoustic)menu.push(['slope','北冰洋陆坡 · 单站'])
    return dataMenu('surveyLine','测线',[...menu,['custom','自选当前批次']],line)+
      (line==='custom'?inp('fileOrder','文件序号 · 按测线顺序',v.fileOrder??(currentData.builtin?'2,10':'1,2'))+
        '<details><summary>当前文件顺序</summary><div class="hint">'+currentData.names.map((s,i)=>esc(i+1+'　'+s)).join('<br>')+'</div></details>':
        '<div class="meta">'+(line==='slope'?'6904086 → 90°':presets[line][1].join(' → '))+'</div>')
  }
  function request(v){
    const depths=csvNums(v.depths)
    if(depths.length>64||depths.some((z,i)=>z<0||z>12000||i>0&&z<=depths[i-1]))
      throw Error('请输入 1–64 个递增的断面深度，范围 0–12000 m。')
    const [top,bottom,angle]=csvNums(v.raySet)
    if(top<0||bottom>12000||top>=bottom||angle<.1||angle>10||+v.bearing<0||+v.bearing>360)
      throw Error('请核对方位角和声线参数。')
    if(Object.hasOwn(presets,v.surveyLine))
      return {preset:v.surveyLine,order:presetOrders[v.surveyLine].slice()}
    const order=csvNums(v.fileOrder)
    if(v.surveyLine!=='custom'||order.length<2||order.length>32||new Set(order).size!==order.length||
      !order.every(i=>Number.isInteger(i)&&i>=1&&i<=32))throw Error('请按顺序选择 2–32 份不同的观测文件。')
    return {preset:false,order}
  }
  // Segments are continuous only between consecutive accepted original
  // levels. Their intersections retain internal holes in the common range.
  function intervals(rows){
    const spans=[]
    for(let j=1;j<rows.length;j++){
      const a=rows[j-1],b=rows[j]
      if(b.gap)continue
      if(spans.at(-1)?.[1]===a.z)spans.at(-1)[1]=b.z
      else spans.push([a.z,b.z])
    }
    return spans
  }
  function common(a,b){
    const spans=[]
    for(let i=0,j=0;i<a.length&&j<b.length;){
      const top=Math.max(a[i][0],b[j][0]),bottom=Math.min(a[i][1],b[j][1])
      if(top<bottom)spans.push([top,bottom])
      if(a[i][1]<b[j][1])i++;else j++
    }
    return spans
  }
  function model(job){
    if(cache.has(job))return cache.get(job)
    const of=kind=>job.rows.filter(r=>r.kind===kind)
    const casts=new Map(of('profile3d').map(p=>[id(p),p.levels]))
    const sites=of('section_station').map(s=>{
      const rows=(casts.get(id(s))||[]).map((r,i,list)=>({
        level:r.level,p:r.p_dbar,z:r.depth_m,t:r.ct_c,s:r.sa_g_kg,rho:r.rho_kg_m3,
        sigma:r.sigma0_kg_m3,c:r.speed_m_s,t90:r.t90_c,sp:r.sp,
        gap:i>0&&(!r.connected_to_previous||r.level!==list[i-1].level+1||r.depth_m-list[i-1].depth_m>100)
      }))
      const date=new Date(Date.UTC(1950,0,1)+Math.round(86400*s.juld)*1000).toISOString().slice(0,16).replace('T',' ')
      return {...s,id:s.wmo,rows,date,spans:intervals(rows)}
    })
    const legs=of('transport_leg'),total=of('transport_summary')[0],front=of('front_summary')[0]
    const coverage=legs.map((_,i)=>common(sites[i].spans,sites[i+1].spans))
    const route={sites,legs,coverage,total,front,active:0,depth:0,km:sites.at(-1).distance_km}
    cache.set(job,route)
    return route
  }
  const current=()=>topic==='study'&&studyKind==='transect'&&jobOutput?.rows?model(jobOutput):null
  function start(){
    const line=current()
    chartFolded=false
    line.active=Math.floor((line.sites.length-1)/2)
    globeYaw=0;globeLat=line.sites[line.active].lat*Math.PI/180
    cameraTo(clamp(.265-.06*Math.log2(Math.max(1,line.km/450)),0,.265))
  }
  function pick(i,j){
    const line=current()
    if(!line?.sites[i])return
    readStudy()
    line.active=i
    if(j!=null)line.depth=j
    globeYaw=0;globeLat=line.sites[i].lat*Math.PI/180
    panel();calculate()
    if(mobile.matches)visibility(false,false)
  }
  function stationMenu(r){
    const p=r.sites[r.active]
    return '<section>'+heading('pin','测线站位')+
      selectList('station',r.sites.map((s,i)=>[i,i+1+' · '+label(s)]),r.active,'测线站位')+
      '<div class="meta">'+p.date+' UTC<br>'+coords(p)+'</div></section>'
  }
  const fmtSpan=a=>a.length?a.map(([lo,hi])=>fmt(lo,1)+'–'+fmt(hi,1)).join(' / ')+' m':'无共同连续水层'
  function results(out){
    const r=current()
    sourceText='每份文件取主剖面。按测线顺序连接，站间颜色为线性估计。原层不连续或相隔超过 100 m 时留空。'
    if(!r)return {charts:[],metrics:[],download:{}}
    const {sites,active,depth,total,legs,front,coverage}=r
    const p=sites[active],l=p.levels[depth]
    out.download={output:jobOutput}
    combinedStudy(out,jobOutput)
    out.transect=r
    out.download.transect={active_station:active,depth_m:l.depth_m,common_depth_intervals_m:coverage,
      display:{horizontal:'linear_local_neighbours_only',vertical:'linear_consecutive_samples',max_gap_m:100}}
    out.metrics=[['测线长度',fmt(r.km,1),'km'],['观测跨度',fmt(total.time_span_h),'h'],
      ['全线相对输运',fmt(total.left_relative_sv,4),'Sv'],['锋面候选',front.candidates+'/'+front.eligible,'个']]
    out.charts=variables.map(([k,key,name,unit])=>({title:name+'剖面',depth:true,observed:true,fieldKey:key,
      xUnit:unit,yUnit:'m',series:[{name:label(p),points:p.rows.map(a=>[a[k],a.z,a.gap])}]}))
    const [,key,title,unit]=variables[chartAt]||variables[0]
    const stations=sites.map((s,i)=>'<button type="button" data-cast="'+i+'" aria-pressed="'+(i===active)+'">'+
      '<strong>'+esc(i+1+' · '+label(s))+'</strong><span>'+fmt(s.distance_km,1)+' km</span><small>'+s.date+' UTC</small>'+
      '<small>'+s.levels.filter(x=>finite(x[key])).length+' / '+s.levels.length+'</small></button>').join('')
    const segment=i=>(i+1)+' → '+(i+2)
    const details=legs.map((g,i)=>{
      const cells=sites[i+1].levels.filter((v,j)=>finite(v[key])&&finite(sites[i].levels[j][key])).length
      return '<div class="lineLeg"><div class="row"><strong>'+segment(i)+'</strong><span>'+fmt(g.leg_km,1)+' km · Δt '+fmt(g.time_offset_h)+' h</span></div>'+
        '<div class="meta">共同覆盖 '+fmtSpan(coverage[i])+' · '+cells+' / '+p.levels.length+'</div>'+
        '<div class="row"><span>'+esc(reasons[g.status]||g.status)+'</span><strong>'+fmt(g.left_relative_sv,5)+' Sv</strong></div></div>'
    }).join('')
    const layers=legs.flatMap((g,i)=>g.layers.map(v=>[segment(i),v.top_dbar+'–'+v.bottom_dbar,
      fmt(v.top_left_relative_m_s,6),fmt(v.bottom_left_relative_m_s,6),fmt(v.left_relative_sv,6)]))
    const strongest=front.strongest
    const origin=p.rows.findIndex(a=>a.level===l.source_levels[0])
    const offset=Math.max(0,Math.min(origin-750,p.rows.length-1500))
    const raw=p.rows.slice(offset,offset+1500).map(a=>[a.level,fmt(a.p),fmt(a.z),fmt(a.t90,4),fmt(a.sp,4),fmt(a.t,4),fmt(a.s,4),fmt(a.c,3),fmt(a.rho,3)])
    const marked=new Set(l.source_levels)
    const layersTable=table(['层','dbar','m','T₉₀ °C','SP','CT °C','SA g/kg','c m/s','ρ kg/m³'],raw)
      .replace(/<tr><td>(\d+)<\/td>/g,(row,n)=>marked.has(+n)?row.replace('<tr>','<tr class="lineMatch">'):row)
    out.lineHead='<section id="lineSites">'+heading('pin','测线站位')+
      '<div class="meta">累计距离 · 有效定深点</div>'+stations+'</section>'+
      '<section id="lineSample">'+heading('profile',label(p))+
      '<div class="row"><strong>'+l.depth_m+' m · '+fmt(l[key],4)+' '+unit+'</strong><span>'+source(l)+'</span></div>'+
      '<details id="lineLayers"><summary>逐层观测 · '+p.rows.length+'</summary>'+layersTable+
      (p.rows.length>1500?'<p class="meta">仅显示所选深度附近的 1,500 层，完整结果可导出。</p>':'')+'</details></section>'
    out.extra='<section>'+heading('layers',title+' · '+unit)+
      table(['深度 m',unit,'方法 · 原层号'],p.levels.map(v=>[v.depth_m,fmt(v[key],4),source(v)]))+'</section>'+
      '<section>'+heading('wave','区段与相对输运')+'<p class="meta">以 700 dbar 为零速参考面，向测线左侧为正。Δt 为后一站减前一站。</p>'+
      (total.status==='complete'?'':'<p class="lineWarn">'+esc(reasons[total.status]||total.status)+' · 总量留空</p>')+
      details+table(['区段','dbar','上界 m/s','下界 m/s','Sv'],layers)+'</section>'+
      '<section>'+heading('chart','温度梯度 · °C/km')+
      '<p class="meta">保守温度梯度绝对值达到 0.005 °C/km 标为候选。仅统计同期相邻站的共同有效深度。</p>'+
      (strongest?'<p>最强梯度 '+segment(strongest.from_station)+' · '+strongest.depth_m+' m · '+fmt(strongest.ct_c_per_km,6)+' °C/km</p>':'')+
      table(['区段','深度 m','°C/km'],jobOutput.rows.filter(a=>a.kind==='section_gradient'&&a.candidate).map(a=>[segment(a.from_station),a.depth_m,fmt(a.ct_c_per_km,6)]))+
      '</section>'+out.extra
    return out
  }
  // Rasterize once per selection or resize. Sample each cast from top to
  // bottom in one pass, then interpolate only inside a valid adjacent leg.
  function feature(r){
    const [,key,name,unit]=variables[chartAt],p=r.sites[r.active],cell=p.levels[r.depth]
    const title=name+'断面'
    el('showFeature').textContent='展开主图 · '+title
    el('feature').innerHTML='<div class="row"><h2>'+title+'</h2><span class="readout" id="readout">'+
      esc(p.wmo)+' · '+cell.depth_m+' m · '+fmt(cell[key],3)+' '+unit+'</span>'+
      '<button type="button" class="square" data-act="fold-chart" aria-label="收起主图" title="收起主图">'+ico('close')+'</button></div>'+
      '<canvas id="curtain" tabindex="0" aria-label="横轴为累计距离，纵轴为深度。点选站位和深度，或用方向键移动。"></canvas>'+
      '<div class="lineKey"><span id="cmin"></span><i></i><span id="cmax"></span><span>白点为定深值，空白为缺测或不可连接</span></div>'
  }
  function paint(c,r){
    const {sites,active,depth,km}=r
    const [k,key,,unit]=variables[chartAt]
    const W=c.clientWidth,H=c.clientHeight,d=Math.min(2,devicePixelRatio)
    if(!W||!H)return
    c.width=Math.round(W*d);c.height=Math.round(H*d)
    const b=c.getContext('2d')
    b.scale(d,d)
    const L=W>560?64:45,R=W-34,T=22,B=H-28,w=R-L,h=B-T
    const levels=sites[0].levels
    const top=levels[0].depth_m,bottom=levels.at(-1).depth_m
    const zmin=top===bottom?Math.max(0,top-1):top,zmax=top===bottom?bottom+1:bottom
    const y=z=>T+h*(z-zmin)/(zmax-zmin)
    const xs=sites.map((s,i)=>L+w*(km?s.distance_km/km:i/(sites.length-1)))
    const n=Math.ceil(h*d),dy=h/n
    let lo=Infinity,hi=-Infinity
    const observe=x=>{if(finite(x)){lo=Math.min(lo,x);hi=Math.max(hi,x)}}
    const columns=sites.map(s=>{
      for(const l of s.levels)observe(l[key])
      const a=s.rows,v=new Float64Array(n).fill(NaN)
      for(let j=0,i=1;j<n;j++){
        const z=zmin+(j+.5)*(zmax-zmin)/n
        while(i<a.length&&a[i].z<z)i++
        if(!a[i]||a[i].gap||a[i-1].z>z)continue
        v[j]=a[i-1][k]+(a[i][k]-a[i-1][k])*(z-a[i-1].z)/(a[i].z-a[i-1].z)
        observe(v[j])
      }
      return v
    })
    el('cmin').textContent=fmt(lo,3)
    el('cmax').textContent=fmt(hi,3)+' '+unit
    const ramp=v=>oceanRamp(hi===lo ? .5 : (v-lo)/(hi-lo))
    b.fillStyle='#071522';b.fillRect(L,T,w,h)
    for(let i=0;i<sites.length;i++){
      const x=xs[i],x0=xs[i-1]
      for(let j=0;j<n;j++){
        const v=columns[i][j],u=columns[i-1]?.[j]
        if(!finite(v))continue
        if(sites[i].link==='local'&&finite(u)&&x>x0){
          const grad=b.createLinearGradient(x0,0,x,0)
          for(let t=0;t<=1;t+=.25)grad.addColorStop(t,ramp(u+t*(v-u)))
          b.fillStyle=grad;b.fillRect(x0,T+j*dy,x-x0,dy+.5)
        }
        b.fillStyle=ramp(v);b.fillRect(x-3,T+j*dy,6,dy+.5)
      }
    }
    b.font='12px "Segoe UI",sans-serif';b.textAlign='right'
    const yticks=Math.max(1,Math.min(5,Math.floor(h/33)))
    for(let i=0;i<=yticks;i++){
      const z=zmin+i*(zmax-zmin)/yticks
      b.fillStyle='#d5eaf8';b.fillText(fmt(z,1)+(i?'':' m'),L-8,y(z)+4)
      b.fillStyle='#f8fcff2b';b.fillRect(L,y(z),w,1)
    }
    b.textAlign='center'
    let last=-100
    for(const [i,s] of sites.entries()){
      const x=xs[i],selected=i===active
      b.fillStyle=selected?'#ffe2a9':'#d0f9ff65'
      b.fillRect(x-1,T,selected?2:1,h)
      if(selected||x-last>73&&Math.abs(x-xs[active])>73){
        b.fillStyle=selected?'#ffd67d':'#d8ecff'
        b.fillText(s.wmo,x,T-7);b.fillText(fmt(s.distance_km,1)+' km',x,B+17)
        last=x
      }
      for(const l of s.levels){
        if(!finite(l[key]))continue
        b.fillStyle='#fff';b.strokeStyle='#052134';b.lineWidth=1
        b.beginPath();b.arc(x,y(l.depth_m),2.8,0,Math.PI*2);b.fill();b.stroke()
      }
    }
    const Y=y(levels[depth].depth_m)
    b.strokeStyle='#ffdf8d';b.lineWidth=2;b.beginPath();b.arc(xs[active],Y,6,0,Math.PI*2);b.stroke()
    const nearest=(a,v)=>a.reduce((best,x,i)=>Math.abs(x-v)<Math.abs(a[best]-v)?i:best,0)
    c.onclick=e=>pick(nearest(xs,e.offsetX),nearest(levels.map(l=>y(l.depth_m)),e.offsetY))
    c.onkeydown=e=>{
      const step={ArrowLeft:[-1,0],ArrowRight:[1,0],ArrowUp:[0,-1],ArrowDown:[0,1]}[e.key]
      if(!step)return
      e.preventDefault();e.stopPropagation()
      pick(clamp(active+step[0],0,sites.length-1),clamp(depth+step[1],0,levels.length-1))
      el('curtain').focus({preventScroll:true})
    }
  }
  let observer
  function attach(r){
    observer?.disconnect()
    if(!r)return
    const c=el('curtain')
    observer=new ResizeObserver(()=>paint(c,r))
    observer.observe(c)
    for(const button of el('lineSites').querySelectorAll('button'))button.onclick=()=>pick(+button.dataset.cast)
    const raw=el('lineLayers')
    const focus=()=>{
      const row=raw.querySelector('.lineMatch'),scroll=raw.querySelector('.dataTable')
      if(raw.open&&row)scroll.scrollTop+=row.getBoundingClientRect().top-scroll.getBoundingClientRect().top-48
    }
    raw.ontoggle=focus
    if(raw.open)focus()
  }
  // Subdivide short eligible legs on the sphere, so a dateline crossing
  // never draws a chord across the opposite hemisphere.
  function geometry(r){
    const normals=r.sites.map(s=>GeoFrame.normal(s,siteLon,siteLat))
    return normals.map((v,i)=>{
      const path=[]
      if(i&&r.sites[i].link==='local'&&r.coverage[i-1].length){
        const prev=normals[i-1]
        for(let j=0;j<=16;j++){
          const q=v.map((n,k)=>prev[k]+j*(n-prev[k])/16),len=Math.hypot(...q)
          path.push(q.map(n=>n/len))
        }
      }
      return {v,path,km:r.sites[i].distance_km,selected:i===r.active,valid:r.sites[i].rows.length>0}
    })
  }
  function globe(route,b,pin,dot,along){
    const point=([x,v,z])=>(matrix[2]*x+matrix[5]*v+matrix[8]*z)*(6.8+radius)>radius?
      projected(radius*x,radius*(v-1),radius*z):null
    b.beginPath()
    for(const {path} of route){
      let prev
      for(const v of path){
        const p=point(v)
        if(p){if(prev)b.lineTo(...p);else b.moveTo(...p)}
        prev=p
      }
    }
    b.lineWidth=5;b.strokeStyle='#03172999';b.stroke()
    b.lineWidth=2.2;b.strokeStyle='#a7fff6';b.stroke()
    for(const s of route){
      const p=point(s.v)
      if(!p)continue
      if(!s.valid)dot(p,4,'#abbac6')
      else pin(p,s.selected?'#ffca62':'#74fff2')
    }
    if(along!=null){
      const km=along/1000,i=route.findIndex((s,j)=>j&&s.km>=km)
      if(i<1)return
      const a=route[i-1],c=route[i],arc=(c.km-a.km)/GeoFrame.radiusKm
      const fraction=(km-a.km)/(c.km-a.km)
      const u=Math.sin((1-fraction)*arc),v=Math.sin(fraction*arc)
      const p=point(a.v.map((n,k)=>(n*u+c.v[k]*v)/Math.sin(arc)))
      if(p){dot(p,5,'#ffe17a');dot(p,3,'#fff')}
    }
  }
  return {controls,request,presetOrders,model,current,start,pick,stationMenu,results,feature,attach,geometry,globe,variables}
})()
