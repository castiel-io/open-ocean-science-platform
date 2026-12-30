// Browser controls and plots for the original hydro routines.
// Metres are used only for section lookups, sea pressure only for transport.
const fieldSpec={
  ct:["保守温度","°C","ct_c"],
  sa:["绝对盐度","g/kg","sa_g_kg"],
  rho:["原位密度","kg/m³","rho_kg_m3"],
  sigma0:["位密度异常","kg/m³","sigma0_kg_m3"],
  speed:["声速","m/s","speed_m_s"]
};
const pickFields=keys=>keys.map(k=>[k,fieldSpec[k][0]]);
function analysisControls() {
  return [
    menu("method","分析项目",[["velocity","相对地转流"],["transport","双站输运"],["transect","多站输运"],["front","锋面候选"],["between","站间插值"],["objective","定深格点"]],"velocity"),
    menu("route","测线方向",[["forward","原序"],["reverse","反向"]],"forward"),
    range("startPressure","积分上界","dbar",10,700,10,10),
    range("endPressure","积分下界","dbar",100,2000,10,1010),
    range("bins","分层数量","层",2,60,1,20),
    range("limit","断面下界","m",100,2000,10,700),
    menu("variable","锋面判据",pickFields(["ct","sa","rho","sigma0"]),"ct"),
    range("gradient","梯度阈值","°C/km",.0001,.02,.0001,.005),
    menu("sampleField","插值变量",pickFields(["ct","sa","rho","sigma0","speed"]),"ct"),
    range("fraction","距首站比例","%",1,99,1,50),
    range("maxKm","最大站距","km",1,500,1,300),
    range("sigmaA","首站标准不确定度","°C",0,1,.01,.1),
    range("sigmaB","次站标准不确定度","°C",0,1,.01,.2),
    menu("mapped","分析变量",pickFields(["ct","sa","sigma0"]),"ct"),
    range("mapDepth","分析深度","m",5,1900,5,100),
    range("ctBackground","背景温度","°C",-2,35,.1,20),
    range("saBackground","背景盐度","g/kg",25,42,.1,35),
    range("sigma0Background","背景位密度异常","kg/m³",10,35,.1,25),
    range("signal","背景标准差","°C",.1,5,.1,2),
    range("noise","观测标准差","°C",.01,2,.01,.2),
    range("length","相关长度","km",40,500,5,140),
    range("radius","搜索半径","km",10,500,5,350)
  ];
}
function visibleSection(v) {
  if(v.kind!=="observed") return this.params.filter(d=>["kind","distance","delta","latitude","reference"].includes(d.key));
  const keys={
    velocity:["reference"],
    transport:["reference","startPressure","endPressure","bins"],
    transect:["reference","route",...(String(v.pressureBounds??"").trim()?[]:["startPressure","endPressure","bins"])],
    front:["variable","gradient","limit"],
    between:["sampleField","fraction","limit","maxKm","sigmaA","sigmaB"],
    objective:["mapped","mapDepth",(v.mapped||"ct")+"Background","signal","noise","length","radius"]
  };
  const unit=k=>fieldSpec[v[k]||"ct"][1];
  const units={gradient:unit("variable")+"/km",sigmaA:unit("sampleField"),sigmaB:unit("sampleField"),signal:unit("mapped"),noise:unit("mapped")};
  return ["kind","method",...keys[v.method||"velocity"]].map(key=>{
    const d=this.params.find(d=>d.key===key);
    return units[key]?{...d,unit:units[key]}:d;
  });
}
function sectionResult(a,b,action,args,extra=[],depths=[]) {
  if(!b || a===b) throw Error("请选择两个观测站。");
  const flow=action==="transport";
  if(action!=="budget" && String(a?.id??a?.wmo)===String(b?.id??b?.wmo)) throw Error("请选择两支不同的浮标。");
  const first=prepareCast(a,flow), second=prepareCast(b,flow);
  if([a,b].some(s=>!Number.isFinite(s.lon)||Math.abs(s.lon)>180||!Number.isFinite(s.juld))) throw Error("缺少站位或观测时刻。");
  const rows=JSON.parse(kernels.sectionAnalysis(...first,...second,action,args.join(","),extra.join(","),depths.join(",")));
  if(!rows) throw Error("两站数据或计算范围不适用，请检查观测层与输入值。");
  return rows;
}
function validLink(status) {
  if(["local","coverage","complete"].includes(status)) return;
  throw Error(({
    same_float:"请另选一支浮标。",
    estimated_time:"两站的时间质控都需要为 1。",
    time_separation:"两站观测时差超过 24 小时。",
    distance:"两站相距需在 1–500 km 之间。",
    latitude:"地转输运需要同半球且绝对纬度 5° 以上的非极点站位。",
    spacing:"两站距离超过所选最大站距。",
    no_data:"两站缺少有效观测层。"
  })[status]||"请检查所选站位和观测时刻。");
}
const stationPair=(a,b)=>"实测 "+a.id+" → "+b.id;
const quantity=(label,value,unit,d=3)=>Number.isFinite(value)?metric(label,value,unit,d):[label,"—",unit];
function observedTransport(a,b,p) {
  const {reference,startPressure:start,endPressure:end}=p, count=Math.round(p.bins);
  if(start>=end) throw Error("积分下界的海压需大于上界。");
  const edges=grid(count+1,i=>start+(end-start)*i/count);
  const transport=sectionResult(a,b,"transport",[reference,...edges]);
  const [total,leg]=transport;
  validLink(leg.status);
  const valid=leg.layers.filter(layer=>layer.left_relative_sv!=null);
  const download={transport}, charts=[];
  if(valid.length) {
    const gap=(end-start)/count*1.001;
    const bins=valid.map(l=>[(l.top_dbar+l.bottom_dbar)/2,l.left_relative_sv]);
    const speed=leg.layers.map(l=>[l.top_dbar,l.top_left_relative_m_s]);
    speed.push([leg.layers.at(-1).bottom_dbar,leg.layers.at(-1).bottom_left_relative_m_s]);
    charts.push({...chart("分层相对输运","dbar","Sv",line("分层输运",bins)),gap});
    if(total.left_relative_sv!=null) {
      let sum=0;
      charts.push(chart("从积分上界累计的输运","dbar","Sv",line("累计输运",[[start,0],
        ...valid.map(l=>[l.bottom_dbar,sum+=l.left_relative_sv])])));
    }
    charts.push({...chart("分层边界流速","dbar","cm/s",line("相对流速",speed.filter(q=>q[1]!=null).map(([x,y])=>[x,100*y]))),gap});
  }
  const source=stationPair(a,b)+"，向左为正。"+(total.left_relative_sv!=null?"相对输运不含参考面背景流。":"参考面或分层有缺测，仅保留可积层，总输运留空。");
  return {source,metrics:[
    quantity("总相对输运",total.left_relative_sv,"Sv"),
    ["有效分层",leg.eligible_layers+" / "+count,"层"],
    metric("站间距",leg.leg_km,"km"),
    metric("参考面",reference,"dbar",0),
    metric("观测时差",leg.time_offset_h,"h")
  ],charts,download};
}
function multiTransport(p) {
  const profiles=globalThis.getOceanSection?.()||[];
  const list=value=>String(value??"").trim().split(/[,，]/).map(s=>decimalValue(s.trim()));
  const custom=String(p.pressureBounds??"").trim();
  const order=String(p.stationOrder??"").trim()?list(p.stationOrder):grid(profiles.length,i=>i+1);
  if(order.length<2||order.length>32||order.some(n=>!Number.isInteger(n)||n<1||n>profiles.length))
    throw Error("请按测线顺序填写 2–32 个主剖面序号，用逗号分隔。");
  if(p.route==="reverse") order.reverse();
  const n=Math.round(p.bins);
  const edges=custom?list(custom):grid(n+1,i=>p.startPressure+(p.endPressure-p.startPressure)*i/n);
  if(edges.length<2||edges.length>64||edges.some((v,i)=>!Number.isFinite(v)||v<0||v>10000||i&&v<=edges[i-1]))
    throw Error("请指定 2–64 个严格递增的海压边界，范围为 0–10000 dbar。");
  const stations=order.map(index=>{
    const s=profiles[index-1];
    if(!(s?.id||s?.wmo)||!Number.isFinite(s.lon)||Math.abs(s.lon)>180||!Number.isFinite(s.juld)||s.position_qc!==1)
      throw Error("主剖面 "+index+" 缺少有效站位或观测时间。");
    return prepareCast(s);
  });
  const field=k=>stations.map(s=>s[k]);
  const transport=JSON.parse(kernels.transectTransport(field(0),field(1),field(2),[p.reference,...edges].join(",")));
  if(!transport) throw Error("请检查主剖面的层序、观测时刻与站位。");
  const [total,...legs]=transport;
  const charts=[];
  function legSeries(title,unit,key) {
    const points=legs.map((leg,i)=>[i+1,leg[key]]).filter(pt=>Number.isFinite(pt[1]));
    if(points.length) charts.push({...chart(title,"段序",unit,line(title,points)),gap:1.01});
  }
  legSeries("各段相对输运","Sv","left_relative_sv");
  legSeries("相邻站距","km","leg_km");
  legSeries("相邻站观测时差","h","time_offset_h");
  const reason={coverage:"层位缺测",latitude:"纬度不适用",same_float:"同一浮标",estimated_time:"时间质控",
    time_separation:"时差超过 24 h",distance:"站距超出 1–500 km",no_data:"缺观测层"};
  const issues=[...new Set(legs.filter(l=>l.status!=="complete").map(l=>reason[l.status]||"站位不适用"))];
  const message={time_span:"全线时差超过 24 h",repeated_float:"有重复浮标",incomplete:issues.join("、")}[total.status];
  const source="主剖面 "+order.join(" → ")+"，向左为正。"+(message?message+"，总量留空。":"输运相对所选参考面。");
  return {source,metrics:[
    quantity("全线相对输运",total.left_relative_sv,"Sv"),
    ["完整区段",total.complete_legs+" / "+total.legs,"段"],
    metric("分层数量",edges.length-1,"层",0),
    metric("参考面",p.reference,"dbar",0),
    metric("观测跨度",total.time_span_h,"h")
  ],charts,download:{transport,stationOrder:order}};
}
function sectionProfiles(section,k,extra=[]) {
  const [name,u,key]=fieldSpec[k];
  const series=section.map(s=>line(s.wmo,s.levels.filter(r=>r[key]!=null).map(r=>[r.depth_m,r[key]])));
  const dz=section[0].levels[1].depth_m-section[0].levels[0].depth_m;
  return {...chart("双站"+name,"m",u,...series,...extra),gap:dz*1.001};
}
function stationDepths(limit) {
  return grid(51,i=>10+(limit-10)*i/50);
}
function observedFront(a,b,p) {
  const {variable:k,gradient:threshold}=p, depths=stationDepths(p.limit);
  const [left,right,summary,...gradients]=sectionResult(a,b,"front",[k,threshold],[],depths);
  validLink(right.link);
  const section=[left,right], [name,u,key]=fieldSpec[k], field=key+"_per_km";
  const units=u+"/km", points=gradients.filter(r=>r[field]!=null).map(r=>[r.depth_m,r[field]]);
  const t=summary.strongest;
  const charts=[];
  if(points.length) {
    charts.push({...chart(name+"水平梯度","m",units,line("站间梯度",points),
      {...line("正阈值",[[10,threshold],[p.limit,threshold]]),reference:true},
      {...line("负阈值",[[10,-threshold],[p.limit,-threshold]]),reference:true}),gap:(depths[1]-10)*1.001});
    charts.push(sectionProfiles(section,k));
  }
  return {
    source:stationPair(a,b)+"，以梯度绝对值筛选候选层。"+(t?"仅代表站间平均变化。":"所选范围内无共同有效层。"),
    metrics:[metric("候选层",summary.candidates,"层",0),metric("可比较层",summary.eligible,"层",0),
      quantity("最强梯度",t?.[field],units,5),quantity("对应深度",t?.depth_m,"m",1),
      metric("缺测层",summary.unavailable,"层",0)],
    charts,download:{section,front:[summary,...gradients]}
  };
}
function observedBetween(a,b,p) {
  const {sampleField:k,fraction,maxKm,sigmaA,sigmaB}=p, depths=stationDepths(p.limit);
  const [left,right,between]=sectionResult(a,b,"between",[k,maxKm,fraction/100],[sigmaA,sigmaB],depths);
  validLink(between.link);
  const section=[left,right], [name,u]=fieldSpec[k];
  const levels=between.levels.filter(r=>r.value!=null), uncertainty=levels[0]?.standard_uncertainty;
  const curve=(label,sign)=>line(label,levels.map(r=>[r.depth_m,r.value+sign*r.standard_uncertainty]));
  const charts=[];
  if(levels.length) {
    charts.push(sectionProfiles(section,k,[curve(fraction+"% 处",0)]));
    charts.push({...chart(name+"与标准不确定度","m",u,curve("插值",0),curve("+1u",1),curve("−1u",-1)),gap:(depths[1]-10)*1.001});
  }
  return {
    source:stationPair(a,b)+"。"+(levels.length?"站间线性插值，假设两站误差独立。±1u 仅含输入误差。":"所选范围内无共同有效层。"),
    metrics:[metric("距首站",between.distance_km,"km"),quantity("标准不确定度",uncertainty,u,4),
      metric("有效插值层",levels.length,"层",0),metric("站间距",between.leg_km,"km")],
    charts,download:{section,between}
  };
}
function mapDomain(a,b) {
  const wrap=lon=>((lon+540)%360)-180;
  const other=a.lon+wrap(b.lon-a.lon);
  return [wrap(Math.min(a.lon,other)-.35),Math.max(-90,Math.min(a.lat,b.lat)-.35),
    wrap(Math.max(a.lon,other)+.35),Math.min(90,Math.max(a.lat,b.lat)+.35),13,15];
}
function observedObjective(a,b,p) {
  const {mapped:k,signal,noise,length,radius,mapDepth}=p;
  if(radius>3*length) throw Error("搜索半径不能超过相关长度的 3 倍。");
  const background=p[k+"Background"];
  const domain=mapDomain(a,b);
  const [left,right,objective]=sectionResult(a,b,"objective",[k,background,signal,noise,length,radius],domain,[mapDepth]);
  const {nx,ny,cells}=objective, valid=cells.filter(c=>c.status==="ok");
  const [name,u]=fieldSpec[k], charts=[];
  const message=valid.length?"背景场参数为设定值。标准差未计入岸线或时间变化。":
    cells.some(c=>c.status==="time_span")?"共同邻站的时差超过 24 小时。":
    cells.some(c=>c.status==="duplicate")?"浮标重复或站位过近。":
    "格点缺少两站的合格观测，请检查深度、质控和搜索半径。";
  if(valid.length) {
    const width=domain[2]<domain[0]?domain[2]+360-domain[0]:domain[2]-domain[0];
    const lines=grid(ny,j=>cells.slice(j*nx,(j+1)*nx).filter(c=>c.status==="ok")).filter(row=>row.length);
    const samples=[...new Set([Math.floor(lines.length/2),0,lines.length-1])].map(i=>lines[i]);
    for(const [field,label] of [["value",name+"格点估计"],["posterior_sd","场标准差"]]) {
      const series=samples.map(row=>line(row[0].lat.toFixed(2)+"°",row.map(c=>[c.lon<domain[0]?c.lon+360:c.lon,c[field]])));
      charts.push({...chart(label+" · 纬线","经度 °",u,...series),gap:width/(nx-1)*1.001});
    }
  }
  return {
    source:stationPair(a,b)+"，"+mapDepth+" m。"+message,
    metrics:[["有效格点",valid.length+" / "+cells.length,"个"],
      quantity("最小估计",valid.length?Math.min(...valid.map(c=>c.value)):null,u),
      quantity("最大估计",valid.length?Math.max(...valid.map(c=>c.value)):null,u),
      quantity("最小场标准差",valid.length?Math.min(...valid.map(c=>c.posterior_sd)):null,u)],
    charts,grid:{...objective,unit:u},download:{section:[left,right],objective,domain}
  };
}

function observedMixing(p,profile) {
  const vertices=[p.saA,p.ctA,p.saB,p.ctB,p.saC,p.ctC];
  const waterMass=JSON.parse(kernels.observedMix(...prepareCast(profile),vertices.join(",")));
  if(!waterMass) throw Error("三个温盐端元不可重合或共线。请调整盐度或温度。");
  const levels=waterMass.levels, valid=levels.filter(r=>r.fractions);
  const names=["端元 A","端元 B","端元 C"];
  const charts=[];
  if(valid.length) {
    // Show observed samples. Break the line whenever a sample is rejected.
    const fractions=names.map((name,i)=>line(name,valid.map(r=>[r.depth_m,r.fractions[i]*100])));
    const continuous=valid.every((r,i)=>!i || r.level===valid[i-1].level+1 && r.depth_m-valid[i-1].depth_m<=100);
    charts.push({...chart("水团比例随深度变化","m","%",...fractions),gap:continuous?100:1e-9,scatter:!continuous});
  }
  const bounds=[0,1,2,0].map(i=>[vertices[i*2],vertices[i*2+1]]);
  charts.push({...chart("温盐与端元范围","g/kg","°C",
    line("实测剖面",levels.map(r=>[r.sa_g_kg,r.ct_c])),line("端元边界",bounds)),xy:true,scatter:true});
  return {
    source:"实测 "+profile.id+" / "+profile.cycle+"，三端元由参数指定。"+
      (valid.length?"三角形外的层不反演比例。":"全部观测位于三角形外，请调整端元。"),
    metrics:[metric("有效层",waterMass.eligible,"层",0),metric("范围外",waterMass.outside,"层",0),
      ...names.map((name,i)=>metric(name+" 主导",valid.filter(r=>r.dominant===i).length,"层",0))],
    charts,download:{waterMass}
  };
}

function observedOxygen(p,profile) {
  const rows=profile?.rows;
  if(!rows?.length) throw Error("请先选择有效的温盐剖面。");
  const metricUnits=p.oxygenUnit==="mg";
  const concentration=metricUnits?p.oxygen:p.micromoles;
  const water=rows.map(r=>{
    const sample=[r.sp,r.s,r.t90,r.p];
    return sample.every(Number.isFinite)?sample:[];
  });
  const values=kernels.oxygenLevels(water,concentration,p.threshold,metricUnits);
  const z=Number(p.oxygenDepth);
  const index=rows.reduce((best,r,i)=>Math.abs(r.z-z)<Math.abs(rows[best].z-z)?i:best,0);
  if(!values[index].length) throw Error("最近采样层缺少实用盐度或原位温度，或数据超出溶解氧计算范围。");
  const details=rows.map((r,i)=>{
    const d=values[i];
    return {level:r.level,depth_m:r.z,p_dbar:r.p,
      pt0_c:d[0]??null,density_kg_m3:d[1]??null,equilibrium_umol_kg:d[2]??null,
      oxygen_umol_kg:d[3]??null,oxygen_mg_l:d[4]??null,saturation_pct:d[5]??null,
      aou_umol_kg:d[6]??null,hypoxic:d.length?!!d[7]:null};
  });
  const selected=details[index], valid=details.filter(d=>d.hypoxic!=null);
  const continuous=valid.every((r,i)=>!i||r.level===valid[i-1].level+1 && r.depth_m-valid[i-1].depth_m<=100);
  const trace=(title,u,label,key)=>{
    const points=valid.map(d=>[d.depth_m,d[key]]);
    return {...chart(title,"m",u,line(label,points),line("选定层",[[selected.depth_m,selected[key]]])),
      gap:continuous?100:1e-9,scatter:!continuous};
  };
  return {
    source:"实测 "+profile.id+" 的温盐压。各层采用同一输入氧浓度，非溶解氧观测。按最近采样层计算。",
    metrics:[metric("采样深度",selected.depth_m,"m",1),["低氧判定",selected.hypoxic?"低于阈值":"未低于阈值",""],
      metric("平衡浓度",selected.equilibrium_umol_kg,umol,1),metric("饱和度",selected.saturation_pct,"%",1),
      metric("表观耗氧量",selected.aou_umol_kg,umol,1)],
    charts:[trace("平衡溶解氧","µmol/kg","平衡浓度","equilibrium_umol_kg"),
      trace("假定氧浓度下的饱和度","%","饱和度","saturation_pct"),trace("表观耗氧量","µmol/kg","表观耗氧量","aou_umol_kg")],
    download:{oxygenProfile:{levels:details,selected,threshold_mg_l:p.threshold,concentration,unit:metricUnits?"mg/L":"µmol/kg"}}
  };
}

globalThis.budgetChange=function budgetChange(a,b,top=10,bottom=700) {
  if(!a || !b || a.id!==b.id || !a.id || !a.direction || a.direction!==b.direction ||
    !Number.isInteger(a.cycle) || !Number.isInteger(b.cycle) || a.cycle===b.cycle ||
    !Number.isFinite(top)||!Number.isFinite(bottom)||top<0||bottom<=top||bottom>12000) return [];
  let result;
  try {
    result=sectionResult(a,b,"budget",[top,bottom,10,.03]).find(r=>r.kind==="budget_change");
  } catch {return [];}
  if(!result) return [];
  const changes=[];
  const label=result.first+"→"+result.last;
  if(result.heat_delta_j_m2!=null) changes.push(metric("热含量变化 "+label,result.heat_delta_j_m2/1e9,"GJ/m²",3));
  if(result.mld_delta_m!=null) changes.push(metric("混合层变化 "+label,result.mld_delta_m,"m"));
  return changes;
};
