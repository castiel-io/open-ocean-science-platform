// Local observations stay in the closure. Do not replace a prior import
// until the new file has passed its format and model checks.
const oceanFiles = new Map(), jobs = new Map();
const sourceControl=()=>menu("externalSource","数据来源",[["builtin","合成示例"],["local","导入文件"]],"builtin");
const decimalValue=s=>/^[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?$/.test(s)?Number(s):NaN;
function csvLine(text,estuary) {
  const lines=text.trim().split(/\r?\n/);
  const header=lines.shift()?.trim();
  if(estuary && header!=="distance_km,salinity") throw Error("请使用表头 distance_km,salinity。");
  if(!estuary && !["distance_m,depth_m","range_m,depth_m"].includes(header))
    throw Error("请使用表头 distance_m,depth_m 或 range_m,depth_m。");
  const max=estuary?65536:20000;
  if(lines.length<2||lines.length>max) throw Error("需要 2–"+max+" 个采样点。");
  let last=-1;
  return lines.map((raw,i)=>{
    const fields=raw.trim().split(",").map(v=>v.trim());
    const x=decimalValue(fields[0]),y=decimalValue(fields[1]);
    const prefix="第 "+(i+2)+" 行";
    if(fields.length!==2||!Number.isFinite(x)||x<0||x<=last)
      throw Error(prefix+"需为两列数据，距离从非负值严格递增。");
    last=x;
    if(estuary) {
      if(fields[1]===""||fields[1]==="NA")return [x];
      if(!Number.isFinite(y)||y<0||y>50)throw Error(prefix+"盐度需在 0–50，缺测请用 NA。");
    } else {
      if(!i&&x!==0)throw Error("沿海断面起点距离必须为 0 m。");
      if(!Number.isFinite(y)||y<1||y>12000)throw Error(prefix+"水深需在 1–12000 m，沿海断面不能有缺测。");
    }
    return [x,y];
  });
}

async function prepareLine(type,file) {
  const id={"estuary-line":"estuary","coast-line":"tsunami","ext-currents":"drift"}[type];
  if(!id) throw Error("未知断面类型。");
  const size=id==="drift"?1:4;
  if(!file || !file.size || file.size>size*1048576) throw Error("请提供一份非空文件，最大 "+size+" MiB。");
  let text;
  try {text=new TextDecoder("utf-8",{fatal:true}).decode(await file.arrayBuffer()).trim();}
  catch {throw Error("请使用 UTF-8 编码。");}
  const name=file.name;
  if(id==="drift") {
    const field=kernels.openDriftGrid(text);
    if(!field.length)throw Error("请检查流场的网格尺寸、时间和流速分量。");
    const params=fieldControls(JSON.parse(text));
    return {name,field,params,file};
  } else {
    const data=csvLine(text,id==="estuary");
    if(id==="estuary") {
      if(kernels.estuaryLine(data,0,35,.2,20,0,0,0)==="null")
        throw Error("请核对河口断面，站距至少为 0.000001 km，总长不超过 40080 km。");
      return {name,data,file};
    } else {
      const wave=kernels.coastalLine(data,false,0,0,0,0);
      if(!wave.length) throw Error("请检查沿海断面，间距至少为 0.001 m，总长不超过 20000 km。");
      return {name,data,wave,file};
    }
  }
}

function installLine(id,record) {
  const ids=id==="tsunami"||id==="surge"?["tsunami","surge"]:[id];
  const prior=ids.map(key=>oceanFiles.get(key));
  for(const key of ids)oceanFiles.set(key,record);
  return ()=>ids.forEach((key,i)=>prior[i]?oceanFiles.set(key,prior[i]):oceanFiles.delete(key));
}
globalThis.loadOceanLine=async function loadOceanLine(type,file) {
  const ticket=Symbol(); jobs.set(type,ticket);
  const record=await prepareLine(type,file);
  if(jobs.get(type)!==ticket) throw Error("已选择新的文件。");
  const id=record.field?"drift":record.wave?"tsunami":"estuary";
  installLine(id,record);
  return id;
};
globalThis.loadOceanLine.prepare=prepareLine;
globalThis.loadOceanLine.install=installLine;
globalThis.loadOceanLine.input=id=>oceanFiles.get(id)?.file;

function localEstuary(file,p) {
  const {riverSalt,seaSalt,plumeThreshold,maxGap,inSalt,outSalt}=p;
  if(riverSalt>=seaSalt)throw Error("河水盐度需低于海水盐度。");
  const enabled=p.balance==="yes";
  const records=JSON.parse(kernels.estuaryLine(file.data,riverSalt,seaSalt,plumeThreshold/100,maxGap,
    enabled?p.discharge:0,inSalt,outSalt));
  if(records===false)throw Error("交换流量要求河水盐度低于出流，出流盐度低于入流，且两层盐差至少为 0.01。");
  if(!records) throw Error("断面或淡水判据不适用。");
  const summary=records[0], points=records.slice(1,enabled?-1:undefined);
  const transect=(name,key,mult=1)=>{
    const pairs=[];
    let prev;
    for(const r of points) {
      if(r[key]==null){prev=null;continue;}
      const pair=[r.km,r[key]*mult];
      if(!prev || r.km-prev.km>maxGap+1e-12)pair.push(true);
      pairs.push(pair);prev=r;
    }
    return line(name,pairs);
  };
  const metrics=[quantity("羽流范围",summary.plume_km,"km",3),metric("羽流段数",summary.spans.length,"段",0),
    metric("有效站点",summary.used,"站",0),metric("缺测站",summary.missing,"站",0),metric("超出端元",summary.outside,"站",0)];
  if(enabled) {
    const flow=records.at(-1);
    metrics.splice(2,0,metric("海水入流",flow.inflow_m3_s,"m³/s",1),metric("混合水出流",flow.outflow_m3_s,"m³/s",1));
  }
  const charts=[],salinity=transect("盐度","salinity"),fresh=transect("淡水","fresh_fraction",100);
  if(fresh.points.length)charts.push({...chart("河口淡水占比","km","%",fresh,line("阈值",[[points[0].km,plumeThreshold],[points.at(-1).km,plumeThreshold]])),gap:maxGap,scatter:points.length<300});
  if(salinity.points.length)charts.push({...chart("沿途盐度","km","实用盐度",salinity),gap:maxGap,scatter:points.length<300});
  return {source:file.name+" · 不跨越缺测或超距间隔。"+(summary.used?"":"没有可用于估计淡水占比的站点。"),
    metrics,charts,download:{estuary:records,externalFiles:[file.name]}};
}

function importedCoast(file,p,setup) {
  const rows=setup?kernels.coastalLine(file.data,true,p.pressure,p.referencePressure,p.wind,p.drag):file.wave;
  if(!rows.length)throw Error("风压扰动超过局地水深的 20%，稳态近似失效。请减小风速或气压差。");
  const end=rows.at(-1), km=r=>r[0]/1000;
  const curve=(name,col)=>sample(rows,name,km,r=>r[col]);
  const profile={...chart("沿途水深","km","m",sample(file.data,"水深",km,r=>r[1])),depth:true};
  const download={externalFiles:[file.name],waterPath:file.data.map(([distance_m,depth_m])=>({distance_m,depth_m}))};
  if(setup) {
    download.surge=rows.map(([distance_m,total_m,wind_m,pressure_m])=>({distance_m,total_m,wind_m,pressure_m}));
    return {source:file.name+" · 向终点吹为正。仅作教学，不用于预警。",download,
      metrics:[metric("总增水",end[1],"m",3),metric("风致增水",end[2],"m",3),metric("气压增水",end[3],"m",3)],
      charts:[chart("沿程水位变化","km","m",curve("总增水",1),curve("风致",2),curve("气压",3)),profile]};
  }
  download.waveTravel=rows.map(([distance_m,elapsed_s,speed_m_s,depth_m])=>({distance_m,elapsed_s,speed_m_s,depth_m}));
  return {source:file.name+" · 一维浅水长波，仅作教学，不用于预警。",download,
    metrics:[metric("传播用时",end[1]/60,"min",2),speed(rows[0][2],"起点波速"),speed(end[2],"终点波速"),
      metric("平均波速",end[0]/end[1],"m/s",1)],
    charts:[chart("累计传播时间","km","min",sample(rows,"走时",km,r=>r[1]/60)),chart("局地长波速度","km","m/s",curve("波速",2)),profile]};
}

function attachLines(lab) {
  const builtin=lab.params, run=lab.calc;
  const extra=lab.id==="estuary"?[
    range("riverSalt","河水盐度","",0,49,.1,0),range("seaSalt","海水盐度","",1,50,.1,35),
    range("plumeThreshold","淡水占比阈值","%",.1,100,.1,20),range("maxGap","最大站距","km",.01,500,.01,20),
    menu("balance","交换流量",[["no","不计算"],["yes","计算流量"]],"no"),
    range("discharge","径流量","m³/s",1,10000,1,200),range("inSalt","入流盐度","",.1,50,.1,32),
    range("outSalt","出流盐度","",.1,50,.1,22)
  ]:lab.id==="surge"?[range("referencePressure","参考气压","hPa",900,1100,.25,1013.25),range("drag","风阻系数","",0,.005,.0001,.0014)]:[];
  const source=sourceControl();
  lab.params=[source,...builtin,...extra];
  lab.visibleParams=function(v) {
    if(!oceanFiles.has(lab.id))return builtin;
    if(v.externalSource!=="local")return [source,...builtin];
    if(lab.id==="estuary")return [source,...(v.balance==="yes"?extra:extra.slice(0,5))];
    if(lab.id==="surge")return [source,...builtin.slice(0,2),...extra];
    return [source];
  };
  lab.calc=(p,profile)=>{
    if(p.externalSource!=="local")return run(p,profile);
    const file=oceanFiles.get(lab.id);
    if(!file)throw Error("请先导入对应的断面文件。");
    return lab.id==="estuary"?localEstuary(file,p):importedCoast(file,p,lab.id==="surge");
  };
}

const wrapLon=x=>((x+180)%360+360)%360-180;
function fieldControls(g) {
  const {cells,nx,ny,times_s:t,west,south,dx,dy}=g, total=nx*ny;
  let best=Infinity,origin;
  for(let i=0;i<cells.length;i++) {
    if(!cells[i])continue;
    const col=i%nx,row=Math.floor(i/nx)%ny,frame=Math.floor(i/total);
    const square=col+1<nx&&row+1<ny&&[0,1,nx,nx+1].every(k=>cells[i+k]&&(t.length===1||cells[i+total+k]));
    const x=col+(square?.5:0), y=row+(square?.5:0), lat=south+y*dy;
    if(Math.abs(lat)>89.5)continue;
    const score=(square?0:4)+Math.abs(x/(nx-1)-.5)+Math.abs(y/(ny-1)-.5)+frame;
    if(score<best) {best=score;origin=[wrapLon(west)+x*dx,lat,t[frame]];}
    if(best<1&&frame>0)break;
  }
  if(!origin) throw Error("流场没有可用的起漂位置。");
  const westEdge=wrapLon(west), eastEdge=westEdge+(g.periodic?nx:nx-1)*dx;
  const lo=Math.max(-89.5,south),hi=Math.min(89.5,south+(ny-1)*dy);
  const duration=t.at(-1)-origin[2];
  let dt=86400;
  for(let i=1;i<t.length;i++)dt=Math.min(dt,t[i]-t[i-1]);
  const max=Math.max(.001,dt),step=max<1?.001:1;
  const params=[
    range("flowLon","起漂经度","°E",westEdge,eastEdge,dx/40,origin[0]),
    range("flowLat","起漂纬度","°N",lo,hi,dy/40,origin[1]),
    ...(t.length===1?[]:[range("flowTime","起漂时刻","s",t[0],t.at(-1),(t.at(-1)-t[0])/1000,origin[2])]),
    range("flowDt","积分步长","s",step,max,step,Math.max(step,Math.floor(Math.min(600,max,duration?duration/24:600)/step)*step)),
    range("flowSteps","积分步数","步",1,256,1,24),
    range("flowSeed","随机种子","",0,9999999,1,42)
  ];
  return {params,time:origin[2],seen:new WeakSet()};
}
function toLocal(start,p,imported) {
  const rad=Math.PI/180;
  if(!imported) return [(p[0]-start[0])*6371*rad*Math.cos(start[1]*rad),(p[1]-start[1])*6371*rad];
  const lat=p[1]*rad,base=start[1]*rad,dl=(p[0]-start[0])*rad;
  const e=Math.cos(lat)*Math.sin(dl), n=Math.cos(base)*Math.sin(lat)-Math.sin(base)*Math.cos(lat)*Math.cos(dl);
  const norm=Math.hypot(e,n), dot=Math.sin(base)*Math.sin(lat)+Math.cos(base)*Math.cos(lat)*Math.cos(dl);
  const scale=norm?6371*Math.atan2(norm,dot)/norm:0;
  return [e*scale,n*scale];
}

function driftParams() {
  return [sourceControl(),
    range("mass","初始油量","kg",10,10000,10,1000),range("windEast","东向风速","m/s",-20,20,.5,6),
    range("windNorth","北向风速","m/s",-20,20,.5,2),range("windage","风漂系数","%",0,10,.1,3),
    range("evaporation","蒸发速率","h⁻¹",0,.2,.001,.03),range("entrainment","卷入速率","h⁻¹",0,.2,.001,.01),
    range("diameter","球形粒径","µm",1,300,1,80),range("density","颗粒密度","kg/m³",850,1500,1,1100),
    range("waterDensity","水体密度","kg/m³",950,1100,1,1025),range("viscosity","动力黏度","mPa·s",.5,3,.05,1),
    range("initial","初始深度","m",0,50,.5,2),range("seabed","海床深度","m",1,300,1,30)];
}

function driftVisible(v) {
  const file=oceanFiles.get("drift"), external=file&&v.externalSource==="local";
  const defs=Object.fromEntries(this.params.map(d=>[d.key,d]));
  const scenarios={
    particle:["members","startSd","biasSd"],oil:["mass","windEast","windNorth","windage","evaporation","entrainment"],
    plastic:["diameter","density","waterDensity","viscosity","initial","seabed"]
  };
  const common=external?[...file.params.params,defs.diffusion]:[defs.east,defs.north,defs.diffusion,defs.hours];
  if(external && !file.params.seen.has(v)){
    for(const d of file.params.params)v[d.key]=d.value;
    file.params.seen.add(v);
  }
  return [...(file?[defs.externalSource]:[]),defs.kind,...common,...(scenarios[v.kind]||[]).map(k=>defs[k])];
}
function driftScenario(p) {
  const imported=p.externalSource==="local",file=imported?oceanFiles.get("drift"):null;
  if(imported&&!file)throw Error("请先导入流场 JSON。");
  const {kind,diffusion,startSd,biasSd}=p,members=Math.round(p.members);
  let options=[0,30,0,p.hours*3600/96,96,diffusion,5900400,p.east,p.north];
  if(imported) {
    const settings=Object.fromEntries(file.params.params.map(d=>[d.key,p[d.key]??d.value]));
    options=[wrapLon(settings.flowLon),settings.flowLat,settings.flowTime??file.params.time,settings.flowDt,
      Math.round(settings.flowSteps),diffusion,Math.round(settings.flowSeed)];
  }
  const params=kind==="oil"?[p.mass,p.windEast,p.windNorth,p.windage/100,p.evaporation,p.entrainment]:
    kind==="plastic"?[p.diameter,p.density,p.waterDensity,p.viscosity/1000,p.initial,p.seabed]:[members,startSd,biasSd];
  if(kind==="plastic"&&p.initial>p.seabed)throw Error("初始深度不能超过海床深度。");
  const result=JSON.parse(kernels.driftCase(file?.field||[],kind==="particle"?"ensemble":kind,options,params));
  if(!result)throw Error(kind==="plastic"?"超出斯托克斯沉降模型范围，请减小粒径或密度差。":"请核对起漂位置、步长与物性参数。");
  const [report,baseline]=result, data=report.result;
  const samples=data.samples||baseline, status=data.status||samples[0].status;
  const position=ll=>toLocal(report.start,ll,imported);
  const rows=samples.map(s=>[...position(s.lon_lat),s.elapsed_s/3600,s.surface_kg??s.depth_m,s.evaporated_kg,s.entrained_kg]);
  const end=rows.at(-1), charts=[track(rows)], metrics=[metric("净位移",distanceFromStart(end),"km")];
  const stopped=status==="complete"?"":status==="no_data"?"轨迹在缺测或边界处停止。":"达到步长限制，轨迹提前结束。";
  const source=(file?file.name:"合成旋转流场")+" · "+stopped+"仅作教学。";
  const download={drift:report,...(file?{externalFiles:[file.name]}:{})};
  if(kind==="oil") {
    metrics.push(metric("海面残留",end[3],"kg",1),metric("已蒸发",end[4],"kg",1),metric("已卷入水体",end[5],"kg",1));
    charts.push(chart("油量收支","h","kg",column(rows,"海面",3,2),column(rows,"蒸发",4,2),column(rows,"卷入",5,2)));
  } else if(kind==="plastic") {
    metrics.push(metric("沉降速度",data.down_m_s*1000,"mm/s",3),metric("末端深度",end[3],"m"),
      metric(data.deposited?"触底用时":"漂移时长",end[2],"h"),metric("雷诺数",data.reynolds,"",5));
    charts.push({...chart("微塑料沉降","h","m",column(rows,"深度",3,2),
      line("海床",[[0,p.seabed],[options[3]*options[4]/3600,p.seabed]])),depth:true});
  } else {
    const s=data.spread;
    metrics.push(quantity("50% 包含半径",s?s.r50_m/1000:null,"km",2),quantity("90% 包含半径",s?s.r90_m/1000:null,"km",2),
      metric("完成成员",data.complete,"个",0),metric("中途停止",members-data.complete,"个",0));
    charts.push(chart("离开起点的距离","h","km",sample(rows,"净位移",r=>r[2],distanceFromStart)));
    download.baseline=baseline;
    if(!s)return {metrics,charts,source:source+"完成成员不足，未计算包含半径。",download};
    const ensemble={center:position(s.center),endpoints:data.members.filter(m=>m.status==="complete").map(m=>position(m.endpoint)),
      r50:s.r50_m/1000,r90:s.r90_m/1000,rms:s.rms_m/1000,members,complete:data.complete,unit:"km",seed:report.seed};
    return {metrics,charts,ensemble,download:{...download,ensemble},source:source+"包含半径按完成成员计算。"};
  }
  return {metrics,charts,source,download};
}
