// The study worker already ran the thermodynamic, hydrographic and acoustic
// kernels on the same casts. Partition their integrals at the density MLD.
const combinedStudy=(()=>{
  const cache=new WeakMap()
  const finite=Number.isFinite
  const key=r=>[r.wmo,r.cycle,r.direction,r.profile].join('/')

  // Interpolate volumetric enthalpy for heat, sound speed for travel time.
  // The latter integrates 1500/c(z) - 1 exactly for a linear segment.
  function contribution(a,b,lo,hi,heat){
    if(hi<=lo)return 0
    const dz=b.depth_m-a.depth_m
    const at=(x,y,z)=>x+(y-x)*((z-a.depth_m)/dz)
    if(heat){
      const mid=at(a.rho_kg_m3*a.ct_c,b.rho_kg_m3*b.ct_c,(lo+hi)/2)
      return (hi-lo)*3991.86795711963*mid
    }
    const c=at(a.speed_m_s,b.speed_m_s,lo)
    const r=(at(a.speed_m_s,b.speed_m_s,hi)-c)/c
    return (hi-lo)*(1500/c*(r===0?1:Math.log1p(r)/r)-1)
  }

  function partition(levels,top,bottom,mld,total,heat){
    const none=status=>({status,mixed:null,below:null})
    if(!levels.length)return none('no_data')
    if(top<levels[0].depth_m||bottom>levels.at(-1).depth_m)return none('outside')
    if(!finite(total))return none('gap')
    if(!finite(mld))return none('no_mld')
    let mixed=0,below=0
    for(let i=1;i<levels.length;i++){
      const a=levels[i-1],b=levels[i]
      const lo=Math.max(a.depth_m,top),hi=Math.min(b.depth_m,bottom)
      if(hi<=lo)continue
      if(!b.connected_to_previous||b.level!==a.level+1||b.depth_m-a.depth_m>100)return none('gap')
      mixed+=contribution(a,b,lo,Math.min(mld,hi),heat)
      below+=contribution(a,b,Math.max(mld,lo),hi,heat)
    }
    // Never show a decomposition that disagrees with the original kernel.
    const tolerance=(heat?1e-4:1e-8)+1e-11*(Math.abs(mixed)+Math.abs(below))
    if(!finite(mixed+below)||Math.abs(mixed+below-total)>tolerance)return none('mismatch')
    return {status:'ok',mixed,below}
  }

  function summarize(rows){
    const casts=new Map(),sites=[]
    let settings
    for(const r of rows){
      if(r.profile!==0)continue
      if(r.kind==='section_station'){sites.push(r);continue}
      if(r.kind!=='profile'&&r.kind!=='science'&&r.kind!=='profile3d')continue
      const id=key(r)
      if(!casts.has(id))casts.set(id,{})
      casts.get(id)[r.kind]=r
      if(r.kind==='science')settings=r
    }
    if(!settings||!sites.length)return null
    const {top_m,bottom_m}=settings
    const stations=sites.map(site=>{
      const {profile:p,science:s,profile3d}=casts.get(key(site))
      const levels=profile3d?.levels||[],mld=p.mld_m
      const vertical=s?.vertical,peak=finite(mld)?s?.below_mld?.strongest:null
      const heat=partition(levels,10,700,mld,p.heat_j_m2,true)
      const bias=partition(levels,top_m,bottom_m,mld,vertical?.bias_at_1500_m,false)
      return {
        station:site.station,wmo:p.wmo,cycle:p.cycle,direction:p.direction,profile:p.profile,
        lat:p.lat,lon:p.lon,juld:p.juld,link:site.link,status:p.status,
        position_qc:p.position_qc,time_qc:p.time_qc,accepted:p.accepted,slots:p.slots,
        shallowest_m:levels[0]?.depth_m??null,deepest_m:levels.at(-1)?.depth_m??null,
        section_valid:site.levels.filter(l=>l.method==='sample'||l.method==='linear').length,
        mld_m:mld,heat_j_m2:p.heat_j_m2,heat_split:heat.status,
        mixed_heat_j_m2:heat.mixed,below_heat_j_m2:heat.below,
        intervals:s?.all.intervals??0,negative_n2:s?.all.negative??0,
        pressure_overlap:s?.all.pressure_overlap??0,
        peak_top_m:peak?.top_m??null,peak_bottom_m:peak?.bottom_m??null,
        peak_n2:peak?.n2??null,thermal_n2:peak?.thermal??null,haline_n2:peak?.haline??null,
        peak_pressure_overlap:peak?.pressure_overlap??null,
        min_speed_m_s:s?.minimum.speed_m_s??null,min_speed_depth_m:s?.minimum.depth_m??null,
        two_way_s:vertical?.two_way_s??null,bias_m:vertical?.bias_at_1500_m??null,
        bias_split:bias.status,mixed_bias_m:bias.mixed,below_bias_m:bias.below
      }
    })
    return {
      section_depths_m:sites[0].levels.map(l=>l.depth_m),
      mixed_layer:{reference_m:10,sigma0_increase_kg_m3:0.03},
      heat:{top_m:10,bottom_m:700,reference_ct_c:0},
      acoustic:{top_m,bottom_m,reference_speed_m_s:1500},
      stratification:{peak:'strongest_positive_below_mld',unit:'s^-2'},
      max_gap_m:100,stations
    }
  }

  return function(out,job){
    const rows=job?.rows
    if(!rows?.length)return out
    if(!cache.has(rows))cache.set(rows,summarize(rows))
    const data=cache.get(rows)
    if(!data)return out
    out.download.combined=data
    const {stations,acoustic,section_depths_m}=data
    const count=key=>stations.filter(r=>finite(r[key])).length
    out.metrics=[
      ['可用主剖面',stations.filter(r=>r.status==='included').length+'/'+stations.length,'站'],
      ['有效定深点',stations.reduce((n,r)=>n+r.section_valid,0)+'/'+(stations.length*section_depths_m.length),'个'],
      ['热含量覆盖',count('heat_j_m2'),'站'],['垂直声程覆盖',count('bias_m'),'站']
    ]
    const label=r=>r.wmo+'/'+r.cycle+(r.direction==='D'?'↓':'')
    const scaled=(x,k)=>finite(x)?fmt(x*k):'—'
    const reason={no_data:'无有效层',outside:'超出范围',gap:'缺层',mismatch:'未通过复核'}
    const total=(x,k,status)=>finite(x)?scaled(x,k):reason[status]||'—'
    const mixed=(x,k,status)=>status==='mismatch'?reason.mismatch:scaled(x,k)
    const block=(icon,title,columns,values,note)=>{
      const body=table(['站 / 周期',...columns],stations.map(r=>[label(r),...values(r)]))
      return body.replace('<section>',()=>'<section class="combined">'+heading(icon,title)+'<p class="meta">'+esc(note)+'</p>')
    }
    const warning=stations.some(s=>s.peak_pressure_overlap)?' * 两层压力误差范围重叠。':''
    const prefix=job.comparison?'本次观测 · ':''
    out.extra=block('temp',prefix+'10–700 m 热含量 · GJ/m²',['混合层 m','总量','层内'],
      r=>[fmt(r.mld_m,1),total(r.heat_j_m2,1e-9,r.heat_split),mixed(r.mixed_heat_j_m2,1e-9,r.heat_split)],
      '以保守温度 0 °C 为基准。混合层取 10 m 以下 σ₀ 首次增加 0.03 kg/m³ 处。')+
      block('sound',prefix+acoustic.top_m+'–'+acoustic.bottom_m+' m 测距偏差 · m',['总偏差','层内','层下'],
        r=>[total(r.bias_m,1,r.bias_split),mixed(r.mixed_bias_m,1,r.bias_split),fmt(r.below_bias_m)],
        '按 1500 m/s 测距，正值表示高估。层内、层下以混合层底为界。')+
      block('layers',prefix+'混合层下 N² 峰值 · 10⁻⁵ s⁻²',['峰值','温度项','盐度项'],
        r=>[scaled(r.peak_n2,1e5)+(r.peak_pressure_overlap?'*':''),scaled(r.thermal_n2,1e5),scaled(r.haline_n2,1e5)],
        '只统计相邻原始层，层距不超过 100 m。'+warning)
    return out
  }
})()
