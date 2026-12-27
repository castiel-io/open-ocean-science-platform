// S-profile inputs have already passed parameter and level QC. Recompute the
// water properties in MoonBit and keep gaps out of both plots and the volume.
const bgc=(()=>{
  const options=[["5905091","实测氧 · 阿拉伯海"],["5905142","实测氧 · 南大西洋"],
    ["5904106","实测氧 · 北太平洋"],["5904851","实测氧 · 南太平洋"],["oxygen-cycles","跨周期 · 阿拉伯海"],["chla","叶绿素与氧 · 墨西哥湾"],["bgc-local","本地实测氧"]];
  const cache=new WeakMap();
  let local=null;
  function prepare(raw){
    if(cache.has(raw))return cache.get(raw);
    const values=kernels.oxygenCast(raw.samples,raw.lat);
    const points=[],levels=[];
    let rejected=0;
    for(const [i,r] of raw.samples.entries()){
      const [index,p_dbar,t90_c,sp,sa_g_kg,oxygen_umol_kg,oxygen_error_umol_kg,temp_qc,psal_qc]=r;
      if(!values[i].length)throw Error("水样超出溶解氧计算范围。");
      const [depth_m,oxygen_mg_l,density_kg_m3,saturation_pct,aou_umol_kg,equilibrium_umol_kg,pt0_c,ct_c,sigma0_kg_m3]=values[i];
      while(raw.rejected[rejected]?.index<index){points.push([]);rejected++}
      points.push([index,depth_m,oxygen_mg_l,ct_c,sigma0_kg_m3]);
      levels.push({index,p_dbar,t90_c,sp,sa_g_kg,oxygen_umol_kg,oxygen_error_umol_kg,temp_qc,psal_qc,
        depth_m,oxygen_mg_l,density_kg_m3,saturation_pct,aou_umol_kg,equilibrium_umol_kg,pt0_c,ct_c,sigma0_kg_m3});
    }
    if(!levels.length)throw Error("没有通过质控的测氧层。");
    const data={points,levels};
    cache.set(raw,data);
    return data;
  }
  function result({kind,threshold,gap=60}){
    const raw=kind==="oxygen-cycles"?[oxygenCasts["5905091"],oxygenCasts.second]:
      kind==="bgc-local"?local?.data:oxygenCasts[kind];
    if(Array.isArray(raw))return compare(raw,threshold,gap);
    const full=single(raw,threshold,gap);
    const p=full.download.oxygenProfile;
    if(kind==="bgc-local"&&local.legacy)return full;
    if(p.ecology?.length)return ecology(full);
    if(p.chlorophyll)full.source+=p.chlorophyll.mode==="D"?
      "叶绿素与氧无合格同层观测。":"叶绿素未作延时校正，仅显示氧。";
    return full;
  }
  function single(raw,threshold,gap){
    if(!raw)throw Error("请导入 BGC-Argo 溶解氧剖面。");
    const data=prepare(raw);
    const coverage=JSON.parse(kernels.hypoxia(data.points,threshold,gap));
    if(!coverage?.length)throw Error("请核对测氧深度和间隔。");
    const starts=new Set(coverage.slice(1).map(s=>s.first.index));
    const levels=data.levels.map(r=>({...r,hypoxic:r.oxygen_mg_l<threshold}));
    const layers=coverage.flatMap(s=>s.layers);
    const focus=coverage.reduce((a,b)=>a.minimum.oxygen_mg_l<=b.minimum.oxygen_mg_l?a:b);
    const {minimum,thermocline,pycnocline}=focus;
    const peaks=[
      {label:"温跃层",color:"#ff91ad",unit:"°C/m",peak:thermocline},
      {label:"密跃层",color:"#b6a3ff",unit:"kg/m⁴",peak:pycnocline},
    ];
    const endpoints=new Set(peaks.flatMap(({peak:p})=>p?[p.upper_index,p.lower_index]:[]));
    const interpolated=levels.some(l=>endpoints.has(l.index)&&(l.temp_qc===8||l.psal_qc===8));
    const {samples,...metadata}=raw;
    const date=new Date(Date.UTC(1950,0,1)+raw.juld*86400000).toISOString().slice(0,10);
    const profile={...metadata,date,kind:"argo_adjusted_oxygen",accepted:levels.length,
      threshold_mg_l:threshold,max_gap_m:gap,minimum,coverage,levels};
    const c=raw.chlorophyll??null;
    profile.chlorophyll=c;
    profile.ecology=c?.mode==="D"?JSON.parse(kernels.ecology(data.points,c.samples,c.rejected.map(r=>r.index),threshold,gap)):null;
    const anchor={id:raw.wmo,cycle:raw.cycle,profile:0,lat:raw.lat,lon:raw.lon,date,
      rows:levels.map(r=>({level:r.index,z:r.depth_m,o2:r.oxygen_mg_l,breakBefore:starts.has(r.index)}))};
    const trace=(title,unit,key)=>({
      ...chart(title,"m",unit,line(title,levels.map(r=>[r.depth_m,r[key],starts.has(r.index)]))),
      oxygen:true,peaks,minimumDepth:minimum.depth_m,bands:layers.map(l=>[l.top_m??l.first.depth_m,l.bottom_m??l.last.depth_m]),
    });
    const measured=trace("实测溶解氧","mg/L","oxygen_mg_l");
    measured.series.push(line("低氧阈值",[[levels[0].depth_m,threshold],[levels.at(-1).depth_m,threshold]]));
    const meters=x=>x==null?"未知":x.toFixed(1);
    const metrics=[metric("最低氧浓度",minimum.oxygen_mg_l,"mg/L",3),metric("最低氧深度",minimum.depth_m,"m",1)];
    if(layers.length===1){
      const l=layers[0];
      if(l.thickness_m!=null)metrics.push(["低氧层范围",meters(l.top_m)+" – "+meters(l.bottom_m),"m"]);
      else if(l.top_m!=null)metrics.push(["低氧层上界",meters(l.top_m),"m"]);
      else if(l.bottom_m!=null)metrics.push(["低氧层下界",meters(l.bottom_m),"m"]);
      else metrics.push(["低氧层边界","两侧未知",""]);
      metrics.push(["低氧层厚度",meters(l.thickness_m),l.thickness_m==null?"":"m"]);
    }else{
      metrics.push(["低氧层",layers.length?String(layers.length):"未见低氧",""],["连续观测段",String(coverage.length),""]);
    }
    return {anchor,metrics,peaks,interpolated,focus,source:"BGC-Argo · "+raw.wmo+" / "+raw.cycle+" · "+date+" · "+
      levels.length+" 层有效测氧"+(raw.rejected.length?" · "+raw.rejected.length+" 层剔除":"")+"。"+(layers.length?"橙色标出低氧深度范围。":""),
      charts:[measured,trace("饱和度","%","saturation_pct"),trace("表观耗氧量","µmol/kg","aou_umol_kg")],
      download:{oxygenProfile:profile}};
  }
  function ecology(full){
    const p=full.download.oxygenProfile;
    const peak=p.ecology.reduce((a,b)=>a.mg_m3>=b.mg_m3?a:b);
    const s=peak.structure;
    const samples=new Map(p.chlorophyll.samples.map(([i,x,e])=>[i,{mg_m3:x,error_mg_m3:e}]));
    const joint=p.levels.filter(r=>r.index>=s.first.index&&r.index<=s.last.index&&samples.has(r.index))
      .map(r=>({...r,...samples.get(r.index)}));
    const peaks=full.peaks.map((v,i)=>({...v,peak:i?s.pycnocline:s.thermocline}));
    function trace(title,unit,key){
      return {...chart(title,"m",unit,line(title,joint.map(r=>[r.depth_m,r[key]]))),
        oxygen:true,peaks,pigmentDepth:peak.depth_m,
        bands:s.layers.map(l=>[l.top_m??l.first.depth_m,l.bottom_m??l.last.depth_m])};
    }
    const charts=[trace("叶绿素 a","mg/m³","mg_m3"),trace("实测溶解氧","mg/L","oxygen_mg_l"),
      trace("保守温度","°C","ct_c"),trace("位密度异常","kg/m³","sigma0_kg_m3")];
    charts[1].series.push(line("低氧阈值",[[s.first.depth_m,p.threshold_mg_l],[s.last.depth_m,p.threshold_mg_l]]));
    const metrics=[metric("叶绿素峰值",peak.mg_m3,"mg/m³",3),metric("峰值深度",peak.depth_m,"m",2),
      metric("峰值处溶解氧",peak.oxygen_mg_l,"mg/L",3),peak.integral_mg_m2==null?
        ["段内叶绿素积分","未知",""]:metric("段内叶绿素积分",peak.integral_mg_m2,"mg/m²",2)];
    return {anchor:full.anchor,metrics,charts,peaks,joint,peak,download:full.download,
      source:"BGC-Argo · "+p.wmo+" / "+p.cycle+" · "+p.date+" · "+
        "曲线显示叶绿素峰值所在的连续配对段。三维水柱显示完整测氧剖面。"};
  }
  function compare(raw,threshold,gap){
    const [a,b]=[...raw].sort((x,y)=>x.cycle-y.cycle);
    if(a.wmo!==b.wmo||a.direction!==b.direction||a.cycle===b.cycle||!(b.juld>a.juld))
      throw Error("请选择同一浮标、同一方向、时间先后明确的两个不同周期。");
    const meta=[a,b].flatMap(r=>[r.cycle,r.juld,r.lon,r.lat]);
    const comparison=JSON.parse(kernels.compareCycles(a.wmo,a.direction,meta,prepare(a).points,prepare(b).points,threshold,gap));
    if(!comparison)throw Error("请核对测氧深度和间隔。");
    const before=single(a,threshold,gap),after=single(b,threshold,gap);
    const earlier=before.download.oxygenProfile,later=after.download.oxygenProfile;
    const {days,distance_km,common_m,mean_delta_mg_l:mean,spans}=comparison;
    const rows=spans.flatMap(s=>s.rows.map((r,i)=>({...r,start:i===0})));
    const trace=(title,unit,key)=>{
      const series=(which,cast)=>line("周期 "+cast.cycle,rows.map(r=>[r.depth_m,r[which][key],r.start]));
      return {...chart(title,"m",unit,series("earlier",a),series("later",b)),cycles:true};
    };
    const charts=rows.length?[trace("实测溶解氧","mg/L","oxygen_mg_l"),trace("保守温度","°C","ct_c"),
      trace("位密度异常","kg/m³","sigma0_kg_m3")]:[];
    if(charts.length)charts[0].series.push(line("低氧阈值",[[rows[0].depth_m,threshold],[rows.at(-1).depth_m,threshold]]));
    const metrics=[mean==null?["平均氧变化","未知",""]:metric("平均氧变化",mean,"mg/L",4),
      metric("共同覆盖厚度",common_m,"m",1),metric("观测间隔",days,"天"),metric("站位距离",distance_km,"km")];
    return {anchor:after.anchor,metrics,charts,cycleRows:rows,
      source:"BGC-Argo · "+a.wmo+" · "+earlier.date+" → "+later.date+"。后期减前期，按共同深度加权。三维水柱显示后期观测。",
      download:{oxygenCycles:{kind:"argo_oxygen_cycles",earlier,later,comparison}}};
  }
  return {options,active:p=>options.some(([key])=>key===p.kind),result,
    get local(){return local},
    install(data,files,legacy=false){
      if(Array.isArray(data))compare(data,2,60);
      else prepare(data);
      const old=local;
      local={data,files,legacy};
      return ()=>{local=old};
    }
  };
})();
