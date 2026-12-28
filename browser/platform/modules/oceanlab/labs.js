// Ocean examples. Kernels is a private table of public MoonBit exports.
const range = (key,label,unit,min,max,step,value) => ({key,label,unit,min,max,step,value});
const menu = (key,label,options,value) => ({key,label,options,value});
const metric = (name,n,unit="",digits=2) => [name,Number(n.toFixed(digits)).toFixed(digits),unit];
const line = (name,points) => ({name,points});
const chart = (title,xUnit,yUnit,...series) => ({title,xUnit,yUnit,series});
const column = (rows,name,y,x=0) => line(name,rows.map(r=>[r[x],r[y]]));
const sample = (rows,name,x,y) => line(name,rows.map(r=>[x(r),y(r)]));
const guide = (name,x,y0,y1) => line(name,[[x,y0],[x,y1]]);
const speed = (v,n) => metric(n,v,"m/s",3);
const grid = (n,fn) => Array.from({length:n},(_,i)=>fn(i));
const umol = "µmol/kg";
const chlor = "mg/m³";

// The pressure integral uses original samples. Never interpolate across
// missing levels or outside the covered interval.
function sectionSource(profile) {
  const cast = [];
  for(const r of Array.isArray(profile?.rows) ? profile.rows : []) {
    const last = cast.at(-1);
    if(!r || ![r.p,r.t,r.s].every(Number.isFinite) ||
      r.p < 0 || r.p > 10000 || r.t < 0 || r.t > 38 || r.s < 0 || r.s > 42 ||
      (!last && r.p > 10) ||
      (last && (r.p<=last.p || r.p-last.p>100 ||
        (r.level!=null && last.level!=null && r.level!==last.level+1)))) break;
    cast.push(r);
    if(r.p>=1010) return {cast, label:"当前剖面"};
  }
  return {cast:grid(52,i=>({p:20*i,s:34.7+.5*Math.exp(-i/15),t:3+18*Math.exp(-i/20)})),label:"合成 A 站"};
}

// Keep pressure and the original layer number. A missing depth is never
// replaced by a neighbour and no observed salinity or temperature is smoothed.
function prepareCast(profile,flow=false) {
  if(!profile || !Array.isArray(profile.rows) || profile.rows.length<2)
    throw Error("缺少可用的温盐观测层。请先选择一条有效剖面。");
  if((profile.profile??profile.index??0)!==0 || (profile.scheme!=null && profile.scheme!=="Primary sampling"))
    throw Error("当前为副剖面，请选择同一浮标的主剖面。");
  if((profile.mode!=null && profile.mode!=="D") || (profile.status!=null && profile.status!=="included"))
    throw Error("请选用通过质控的延迟模式主剖面。");
  if(!Number.isFinite(profile.lat) || Math.abs(profile.lat)>90)
    throw Error("剖面缺少有效纬度，无法计算科氏参数。");
  if(flow) {
    if(!profile.id && !profile.wmo) throw Error("地转流需要两站的浮标编号。");
    if(!Number.isFinite(profile.lon) || Math.abs(profile.lon)>180 ||
       !Number.isFinite(profile.juld) || profile.position_qc!==1 || profile.time_qc!==1 ||
       profile.scheme!=="Primary sampling" || profile.profile!==0)
      throw Error("实测双站均需主剖面、有效经纬度和观测时刻，且时间与定位质控均为 1。");
    if(Math.abs(profile.lat)<5 || Math.abs(profile.lat)>=90)
      throw Error("地转流仅适用于绝对纬度不小于 5° 且不在极点的站位。");
  }
  const id=String(profile.wmo??profile.id??"");
  const meta=[profile.cycle??0,profile.lat,profile.lon??0,profile.juld??0,profile.position_qc??0,profile.time_qc??0,
    profile.direction==="A"?1:profile.direction==="D"?-1:0];
  let previousLevel=-1,previousPressure=-1;
  const rows=profile.rows.map(r=>{
    if(!r || !Number.isInteger(r.level) || r.level<0 || r.level>2147483647 ||
       ![r.p,r.s,r.t].every(Number.isFinite) || r.p<0 || r.p>10000 || r.s<0 || r.s>42 || r.t< -4 || r.t>42)
      throw Error("原始层号、海压、绝对盐度或保守温度缺失或超出计算范围。");
    if(r.level<=previousLevel || r.p<=previousPressure)
      throw Error("原始层号和海压必须按采样顺序严格递增。");
    previousLevel=r.level;
    previousPressure=r.p;
    return [r.level,r.p,r.s,r.t,r.t90??0,r.sp??0];
  });
  return [id,meta,rows];
}

function observedFlow(a,b,reference) {
  if(!b) throw Error("请载入并选择第二支浮标的主剖面，或切换到合成邻站。");
  if(String(a?.wmo??a?.id)===String(b.wmo??b.id))
    throw Error("两站不能来自同一支浮标，请选择不同的浮标编号。");
  if(a?.lat*b.lat<0) throw Error("两站分处不同半球，请选择同一半球的两支浮标。");
  const first=prepareCast(a,true), second=prepareCast(b,true);
  if(Math.abs(a.juld-b.juld)>1) throw Error("两站观测时刻相差超过 24 小时，请选择同期剖面。");
  const start=Math.max(10,Math.ceil(Math.max(first[2][0][1],second[2][0][1])));
  const end=Math.floor(Math.min(first[2].at(-1)[1],second[2].at(-1)[1]));
  if(start>=end) throw Error("两站没有共同覆盖的海压区间。");
  if(reference<=start || reference>end)
    throw Error("参考海压需大于 "+start+" dbar 且不超过 "+end+" dbar。");
  const targets=grid(51,i=>start+(reference-start)*i/50);
  const rows=JSON.parse(kernels.observedFlow(...first,...second,targets,reference));
  if(rows===false) throw Error("两站距离超出 1–500 km 范围，请选择相邻站位。");
  if(!rows) throw Error("地转流计算缺少连续有效的两站观测。");
  if(!rows.length) throw Error("两站到参考面之间有缺层或间距超过 100 m，请减小参考海压或更换站点。");
  const top=rows[0], x=r=>r.pressure_dbar;
  return {
    source:"实测双站 "+first[0]+" → "+second[0]+"，正值指向断面左侧。以 "+reference+" dbar 为零速参考面。",
    metrics:[metric(start+" dbar 流速",top.left_relative_m_s*100,"cm/s"),
      metric("动力高度差",top.second_dynamic_m2_s2-top.first_dynamic_m2_s2,"m²/s²",3),
      metric("站间距",top.distance_km,"km"), metric("时差",top.time_offset_h,"h"),metric("参考面",reference,"dbar",0)],
    charts:[
      chart("相对地转流速","dbar","cm/s",sample(rows,"垂直断面方向",x,r=>100*r.left_relative_m_s)),
      chart("动力高度异常","dbar","m²/s²",sample(rows,first[0],x,r=>r.first_dynamic_m2_s2),
        sample(rows,second[0],x,r=>r.second_dynamic_m2_s2))
    ],
    download:{geostrophic:rows}
  };
}

function stableSlab(layers) {
  let start=null, best=null;
  for(const [a,b,n2] of layers) {
    if(n2==null || n2<1e-14 || n2>1) {start=null;continue;}
    if(start===null) start=Math.ceil(a);
    const stop=Math.floor(b);
    if(stop>start && (!best || stop-start>best[1]-best[0])) best=[start,stop];
  }
  return best?"可试 "+best[0]+"–"+best[1]+" m。":"";
}

function observedModes(profile,{top,bottom,count,wavelength}) {
  if(!(top<bottom)) throw Error("下界深度需大于上界深度。");
  const inputs=prepareCast(profile);
  const response=JSON.parse(kernels.observedModes(...inputs,top,bottom,count,wavelength));
  if(!response) throw Error("剖面无法转换为连续的温盐观测层。");
  const [result,layers]=response, segment=layers.filter(([u,v])=>u<bottom && v>top);
  if(result.status!=="ok") {
    const bad=segment.find(([, ,n2])=>n2==null||n2<=0);
    const location=bad?bad[0].toFixed(1)+"–"+bad[1].toFixed(1)+" m ":"";
    const why={
      no_data:"没有可用的温盐观测层。",
      outside:"所选范围超过实测覆盖深度。",
      gap:location+"有缺层或层距超过 100 m。",
      invalid_layer:location+"无法计算浮力频率。",
      nonpositive_n2:location+"的 N² 非正，无法求解稳定层结模态。",
      unresolved:"层厚或浮力频率超出模态求解范围。"
    }[result.status]||"当前水层未求得模态。";
    throw Error(why+stableSlab(layers));
  }
  const waves=result.modes, d=waves[0].dispersion[0];
  const n=segment.flatMap(([a,b,n2])=>[[Math.max(top,a),1000*Math.sqrt(n2)],[Math.min(bottom,b),1000*Math.sqrt(n2)]]);
  const f=result.abs_f_rad_s*1000;
  const band=result.common_upper_rad_s==null?null:[result.common_lower_rad_s*1000,result.common_upper_rad_s*1000];
  const source="实测 "+inputs[0]+" / "+(profile.cycle??"—")+" · "+top+"–"+bottom+" m。"+
    (d.status==="short_wave"?"水平波长需至少为水层厚度的 20 倍。":
      !band?"各层没有共同传播频带。":d.status==="outside_band"?"一阶波频率超出共同传播频带。":"共同频带取 |f| 与最小 N 之间，不代表观测波谱。");
  const metrics=[
    speed(waves[0].speed_m_s,"一阶长波速度"),
    metric("参与计算的水层",result.layers,"层",0),
    ["共同角频率",band?band.map(v=>v.toFixed(4)).join("–"):"无交集",band?"10⁻³ rad/s":""],
    d.status==="ok"?metric("一阶周期",d.period_h,"h",3):
      ["一阶周期",d.status==="short_wave"?"波长过短":"频带外",""],
    d.status==="ok"?speed(d.group_m_s,"一阶群速"):["一阶群速","—",""]
  ];
  const velocities=[line("长波速度",waves.map(m=>[m.order,m.speed_m_s]))];
  for(const [name,key] of [["相速","phase_m_s"],["群速","group_m_s"]]) {
    const points=waves.filter(m=>m.dispersion[0].status==="ok").map(m=>[m.order,m.dispersion[0][key]]);
    if(points.length) velocities.push(line(name,points));
  }
  const charts=[
    chart("垂向位移模态","m","相对位移",...waves.map(m=>line(m.order+" 阶",
      m.displacement.map((v,j)=>[top+j*result.step_m,v])))),
    chart("层结与惯性频率","m","10⁻³ rad/s",line("N",n),line("|f|",[[top,f],[bottom,f]])),
    chart("各阶波速","阶","m/s",...velocities)
  ];
  return {source,metrics,charts,download:{internalWaves:result}};
}

const hydro = {
  id:"hydro",name:"地转流断面",
  source:"当前温盐剖面与合成邻站，缺测时用合成双站。正值指向断面左侧。",
  params:[
    menu("kind","断面来源",[["model","合成邻站"],["observed","实测站位"]],"model"),
    range("distance","站间距","km",25,300,5,100),
    range("delta","邻站表层温差","°C",-3,3,.1,1.5),
    range("latitude","模拟纬度","°N",10,65,1,32),
    range("reference","参考海压","dbar",210,1010,20,1010),
    ...analysisControls()
  ],
  visibleParams:visibleSection,
  calc(p,profile,secondStation) {
    const {kind,distance,delta,latitude,reference}=p;
    if(kind==="observed") {
      if(p.method==="transect") return multiTransport(p);
      if(p.method==="velocity") return observedFlow(profile,secondStation,reference);
      return ({transport:observedTransport,front:observedFront,between:observedBetween,objective:observedObjective})[p.method](profile,secondStation,p);
    }
    const {cast,label}=sectionSource(profile);
    const rows=kernels.section(distance,delta,latitude,reference,cast.map(r=>r.p),cast.map(r=>r.s),cast.map(r=>r.t));
    const a=rows[0];
    return {
      source:label==="当前剖面"?"实测 "+(profile.wmo??profile.id??"温盐剖面")+" 与合成邻站，正值指向断面左侧。":"当前剖面不适用，使用合成双站。正值指向断面左侧。",
      metrics:[metric("10 dbar 流速",a[1]*100,"cm/s"),metric("动力高度差",a[3]-a[2],"m²/s²",3),
        metric("510 dbar 流速",rows[25][1]*100,"cm/s"),metric("参考面",reference,"dbar",0)],
      charts:[
        chart("相对地转流速","dbar","cm/s",sample(rows,"垂直断面方向",r=>r[0],r=>r[1]*100)),
        chart("动力高度异常","dbar","m²/s²",column(rows,label,2),column(rows,"合成邻站",3))
      ]
    };
  }
};

const mixing = {
  id:"mixing",name:"水团混合",
  source:"根据温盐剖面和三个端元估算各水团比例。",
  params:[
    menu("kind","剖面来源",[["observed","实测剖面"],["model","合成示例"]],"observed"),
    ...[["A",33,-1],["B",37.5,-1],["C",36,31]].flatMap(([tag,sa,ct])=>[
      range("sa"+tag,"端元 "+tag+" 盐度","g/kg",0,42,.1,sa),range("ct"+tag,"端元 "+tag+" 温度","°C",-4,42,.5,ct)]),
    range("warm","表层暖水占比","%",0,100,1,55),
    range("fresh","余量中低盐水占比","%",0,100,1,40),
    range("temp","暖水温度","°C",17,30,.5,24)
  ],
  visibleParams(v) {
    return this.params.filter(d=>d.key==="kind" || (["warm","fresh","temp"].includes(d.key)===(v.kind==="model")));
  },
  calc(p,profile) {
    if(p.kind==="observed") return observedMixing(p,profile);
    const {warm,fresh,temp}=p;
    const rows=kernels.mix(warm,fresh,temp), a=rows[0];
    return {
      source:"合成三端元剖面，按绝对盐度与保守温度反演各水团比例。",
      metrics:[metric("暖水",a[1],"%",1),metric("低盐水",a[2],"%",1),metric("冷水",a[3],"%",1),
        metric("表层盐度",a[4],"g/kg"),metric("表层温度",a[5],"°C")],
      charts:[
        chart("水团比例随深度变化","m","%",column(rows,"暖水",1),column(rows,"低盐水",2),column(rows,"冷水",3)),
        chart("温盐关系","g/kg","°C",column(rows,"混合水",5,4),line("端元边界",[[36,temp],[30,12],[34.6,2],[36,temp]]))
      ]
    };
  }
};

const modes = {
  id:"modes",name:"内波模态",
  source:"从当前主剖面或双层示例计算，位移按各阶最大幅值归一化。",
  params:[
    menu("kind","层结来源",[["observed","实测剖面"],["model","双层示例"]],"observed"),
    range("top","上界深度","m",0,11999,1,200),
    range("bottom","下界深度","m",1,12000,1,400),
    range("count","模态阶数","阶",1,8,1,3),
    range("wavelength","水平波长","km",1,500,1,100),
    range("depth","总水深","m",500,5000,50,3000),
    range("upper","上层浮力频率","10⁻³ s⁻¹",2,18,.5,8),
    range("lower","下层浮力频率","10⁻³ s⁻¹",.5,6,.5,1.5),
    range("split","上层厚度占比","%",5,80,1,20)
  ],
  calc(p,profile) {
    if(p.kind==="observed") return observedModes(profile,{...p,count:Math.round(p.count)});
    const {depth,upper,lower,split}=p;
    const rows=kernels.modeShapes(depth,upper,lower,split), z=depth*split/100;
    return {
      source:"合成双层层结，上下边界固定。位移按各阶最大幅值归一化。",
      metrics:[...rows.map((m,i)=>speed(m[0],["一阶波速","二阶波速","三阶波速"][i])),metric("分界深度",z,"m",1)],
      charts:[
        chart("垂向位移模态","m","相对位移",...rows.map((m,i)=>line(["一阶","二阶","三阶"][i],
          m.slice(1).map((v,j)=>[depth*j/(m.length-2),v])))),
        chart("浮力频率","m","10⁻³ s⁻¹",line("N",[[0,upper],[z,upper],[z,lower],[depth,lower]]))
      ]
    };
  }
};

const east = () => range("east","初始东向流速","m/s",-.8,.8,.05,.35);
const north = () => range("north","初始北向流速","m/s",-.8,.8,.05,.15);
const hours = () => range("hours","模拟时长","h",1,48,1,36);
const distanceFromStart = r => Math.hypot(r[0],r[1]);
const track = rows => ({...chart("水平轨迹","东向 km","北向 km",column(rows,"漂移路径",1)),xy:true});

const currents = {
  id:"currents",name:"洋流轨迹",
  source:"合成旋转流场，北纬 30° 起漂。在 1° 网格上线性插值流速。",
  params:[east(),north(),range("shear","每度速度差","m/s",-.8,.8,.05,.45),hours()],
  calc({east,north,shear,hours}) {
    const rows=kernels.paths(0,east,north,shear,hours,0), end=rows.at(-1);
    return {
      metrics:[metric("净位移",distanceFromStart(end),"km"),metric("东向位移",end[0],"km"),
        metric("北向位移",end[1],"km"),speed(Math.hypot(end[3],end[4]),"终点流速")],
      charts:[track(rows),chart("沿途流速","h","m/s",column(rows,"东向",3,2),column(rows,"北向",4,2))]
    };
  }
};

const drift = {
  id:"drift",name:"粒子漂移",
  source:"合成流场与固定随机种子。溢油初始 1 吨，微塑料粒径 80 µm、水深 30 m。",
  params:[
    menu("kind","漂移物",[["particle","粒子"],["oil","溢油"],["plastic","微塑料"]],"particle"),
    east(),north(),range("diffusion","水平扩散系数","m²/s",0,100,1,15),hours(),
    range("members","集合成员","个",4,96,4,24),
    range("startSd","起点标准差","m",0,500,5,15),
    range("biasSd","流速偏差标准差","m/s",0,.15,.005,.01),...driftParams()
  ],
  visibleParams:driftVisible,
  calc:driftScenario
};

const tsunami = {
  id:"tsunami",name:"海啸走时",
  source:"合成海底断面，按浅水长波计算传播时间。仅作教学，不用于预警。",
  params:[
    range("distance","传播距离","km",100,8000,50,3000),
    range("deep","深海水深","m",1500,6500,100,4000),
    range("coast","近岸水深","m",10,300,5,50)
  ],
  calc({distance,deep,coast}) {
    const rows=kernels.tsunami(distance,deep,coast), end=rows.at(-1);
    return {
      metrics:[metric("传播用时",end[1],"min",1),speed(rows[0][2],"深海波速"),speed(end[2],"近岸波速"),
        metric("平均波速",distance*1000/(end[1]*60),"m/s",1)],
      charts:[chart("累计传播时间","km","min",column(rows,"走时",1)),
        chart("局地长波速度","km","m/s",column(rows,"波速",2)),
        {...chart("沿途水深","km","m",column(rows,"水深",3)),depth:true}]
    };
  }
};

const surge = {
  id:"surge",name:"风暴增水",
  source:"合成缓坡，向岸风为正。稳态风应力与气压效应，不用于预警。",
  params:[
    range("wind","向岸风速","m/s",-40,40,1,26),
    range("pressure","海平面气压","hPa",940,1035,1,975),
    range("depth","终点水深","m",20,100,1,30),
    range("distance","风区长度","km",10,120,1,90)
  ],
  calc({wind,pressure,depth,distance}) {
    const rows=kernels.surge(wind,pressure,depth,distance), end=rows.at(-1);
    return {
      metrics:[metric("总增水",end[1],"m",3),metric("风致增水",end[2],"m",3),metric("气压增水",end[3],"m",3)],
      charts:[chart("从外海到近岸的水位变化","km","m",column(rows,"总增水",1),column(rows,"风致",2),column(rows,"气压",3))]
    };
  }
};

const estuary = {
  id:"estuary",name:"河口交换",
  source:"合成河口，按稳态盐量平衡估算交换流量。淡水羽流采用理想化盐度断面。",
  params:[
    range("river","河流流量","m³/s",100,5000,100,1800),
    range("sea","海水实用盐度","",30,38,.5,35),
    range("out","出流实用盐度","",5,28,.5,22),
    range("threshold","淡水占比阈值","%",1,35,1,10)
  ],
  calc({river,sea,out,threshold}) {
    const [inflow,outflow,summary,...points]=JSON.parse(kernels.plume(river,sea,out,threshold));
    return {
      metrics:[metric("海水入流",inflow,"m³/s",1),metric("混合水出流",outflow,"m³/s",1),
        metric("羽流范围",summary.plume_km,"km",1),metric("河口淡水占比",points[0].fresh_fraction*100,"%",1)],
      charts:[chart("淡水占比","km","%",sample(points,"淡水",r=>r.km,r=>100*r.fresh_fraction),
        line("阈值",[[0,threshold],[120,threshold]])),
        chart("离岸盐度","km","实用盐度",sample(points,"混合水",r=>r.km,r=>r.salinity))]
    };
  }
};

const carbonate = {
  id:"carbonate",name:"碳酸盐平衡",
  source:"合成表层海水。固定总碱度，向封闭水体加入 CO₂。",
  params:[
    range("dic","溶解无机碳",umol,1940,2070,5,2000),
    range("alk","总碱度",umol,2220,2380,5,2300),
    range("add","新增无机碳",umol,0,120,2,60),
    range("temp","水温","°C",9,33,.5,22),
    range("salinity","实用盐度","",20,40,.5,35)
  ],
  calc({dic,alk,add,temp,salinity}) {
    const [a,before,after,...rows]=kernels.carbon(dic,alk,add,temp,salinity);
    if(!a) throw Error("该组合超出表层碳酸盐平衡的求解范围。请减小增碳量或调整总碱度。");
    const fields=["dic_umol_kg","ph_total","co2_star_umol_kg","bicarbonate_umol_kg","carbonate_umol_kg",
      "fco2_uatm","pco2_uatm","omega_aragonite","alkalinity_residual_umol_kg"];
    const state=r=>Object.fromEntries(fields.map((k,i)=>[k,r[i]]));
    const carbonate={kind:"carbonate",sp:salinity,temp_c:temp,ta_umol_kg:alk,added_umol_kg:add,
      before:state(before),after:state(after),delta_ph:a[1],hydrogen_change_pct:a[4],delta_pco2_uatm:a[5],
      delta_carbonate_umol_kg:a[6],delta_omega_aragonite:a[7]};
    const compare=(title,unit,name,i)=>chart(title,umol,unit,column(rows,name,i),guide("当前增量",add,rows[0][i],rows.at(-1)[i]));
    return {
      metrics:[metric("pH 总标度",a[0],"",3),metric("pH 变化",a[1],"",3),metric("CO₂ 分压",a[2],"µatm",1),
        metric("文石饱和度",a[3]),metric("氢离子增幅",a[4],"%",1)],
      download:{carbonate},
      charts:[compare("增碳与酸度","pH","pH",1),compare("增碳与分压","µatm","CO₂ 分压",2),
        compare("增碳与文石饱和度","Ω","饱和度",3)]
    };
  }
};

const oxygen = {
  id:"oxygen",name:"溶解氧与低氧",bgc,
  source:"合成水样，密度固定为 1025 kg/m³。按海面气压计算平衡溶解氧。",
  params:[
    menu("kind","水样来源",[["model","合成水样"],["observed","实测温盐压"],...bgc.options],"model"),
    range("gap","最大测氧间隔","m",5,200,5,60),
    menu("oxygenUnit","氧浓度单位",[["mg","mg/L"],["umol","µmol/kg"]],"mg"),
    range("micromoles","溶解氧","µmol/kg",0,500,1,55),
    range("oxygenDepth","采样深度","m",0,12000,1,200),
    range("oxygen","溶解氧","mg/L",0,14,.1,1.8),
    range("temp","位温","°C",0,40,.5,20),
    range("salinity","实用盐度","",0,40,.5,35),
    range("threshold","低氧阈值","mg/L",.5,5,.1,2)
  ],
  visibleParams(v,profile) {
    const params=this.params.map(d=>d.key==="kind"&&!bgc.local?{...d,options:d.options.filter(([k])=>k!=="bgc-local")}:d);
    if(bgc.active(v))return params.filter(d=>["kind","gap","threshold"].includes(d.key));
    if(v.kind!=="observed") return params.filter(d=>["kind","oxygen","temp","salinity","threshold"].includes(d.key));
    const active=["kind","oxygenDepth","oxygenUnit",v.oxygenUnit==="umol"?"micromoles":"oxygen","threshold"];
    return active.map(key=>{
      const d=params.find(x=>x.key===key);
      return key==="oxygenDepth" && profile?.rows?.length?{...d,min:Math.ceil(profile.rows[0].z),max:Math.floor(profile.rows.at(-1).z)}:d;
    });
  },
  calc(p,profile) {
    if(bgc.active(p))return bgc.result(p);
    if(p.kind==="observed") return observedOxygen(p,profile);
    const {oxygen,temp,salinity,threshold}=p;
    const [a,...rows]=kernels.o2(oxygen,temp,salinity,threshold);
    return {
      metrics:[["低氧判定",a[3]?"低于阈值":"未低于阈值",""],metric("平衡浓度",a[0],"mg/L"),
        metric("饱和度",a[1],"%",1),metric("表观耗氧量",a[2],umol,1)],
      charts:[chart("温度与溶解氧","°C","mg/L",column(rows,"平衡浓度",1),column(rows,"水样",2),
        column(rows,"阈值",3),guide("当前位温",temp,0,Math.max(rows[0][1],oxygen)))]
    };
  }
};

const optics = {
  id:"optics",name:"海水透光",radiometry,
  source:"合成双层水体，按单波长计算透射率。下层衰减系数 0.025 m⁻¹。",
  params:[
    menu("kind","水样来源",[["model","双层水体"],["bay","光照与叶绿素 · 巴芬湾"],
      ["med","光照与叶绿素 · 地中海"],["par-local","本地实测光照"]],"model"),
    range("fit","表层拟合深度","m",5,20,1,10),
    range("gap","最大采样间隔","m",1,20,1,5),
    range("depth","目标深度","m",0,250,1,45),
    range("kd","上层衰减系数","m⁻¹",.02,.18,.005,.07),
    range("upper","上层厚度","m",4,100,2,30)
  ],
  visibleParams(v) {
    return this.params.filter(d=>d.key==="kind"||(["fit","gap"].includes(d.key)===(v.kind!=="model")))
      .map(d=>d.key==="kind"&&!radiometry.local?{...d,options:d.options.slice(0,-1)}:d);
  },
  calc(p) {
    if(p.kind&&p.kind!=="model")return radiometry.result(p);
    const {depth,kd,upper}=p;
    const [a,...rows]=kernels.light(depth,kd,upper);
    const percent=a[0]>0&&a[0]<.001?["透射率",a[0].toExponential(2),"%"]:metric("透射率",a[0],"%",3);
    return {
      metrics:[percent,metric("光学厚度",a[1],"",3),metric("1% 光照深度",a[2],"m",1)],
      charts:[chart("透射率随深度衰减","m","%",column(rows,"透射率",1),column(rows,"1% 光照",3),guide("目标深度",depth,0,100)),
        chart("累积光学厚度","m","τ",column(rows,"光学厚度",2),guide("目标深度",depth,0,rows.at(-1)[2]))]
    };
  }
};

const chlorophyll = {
  id:"chlorophyll",name:"叶绿素异常",
  source:"合成月序列，以前三年同月中位数为基线。异常高值不能判定有害藻华。",
  params:[
    range("month","增量峰值月份","月",1,12,1,5),
    range("peak","峰值增量",chlor,0,10,.1,2.5),
    range("factor","异常阈值","倍",1.2,5,.1,2)
  ],
  calc({month,peak,factor}) {
    const rows=kernels.chlorophyll(Math.round(month),peak,factor), m=rows[Math.round(month)-1];
    return {
      metrics:[metric("选定月浓度",m[1],chlor),metric("同月基线",m[2],chlor),metric("相对基线",m[4],"倍"),
        metric("全年异常月份",rows.filter(r=>r[5]).length,"个",0)],
      charts:[chart("叶绿素 a 月变化","月",chlor,column(rows,"当年",1),column(rows,"同月基线",2),column(rows,"异常阈值",3)),
        chart("与基线的比值","月","倍",column(rows,"浓度比",4),line("阈值",[[1,factor],[12,factor]]))]
    };
  }
};

for(const lab of [estuary,tsunami,surge]) attachLines(lab);
globalThis.oceanLabs=[hydro,mixing,modes,currents,drift,tsunami,surge,estuary,carbonate,oxygen,optics,chlorophyll]
  .map(lab=>({...lab,calc(input={},profile,secondStation) {
    const p={};
    for(const item of lab.params) {
      const v=input?.[item.key]??item.value;
      if(item.options) p[item.key]=item.options.find(([key])=>key===v)?.[0]??item.value;
      else p[item.key]=Number.isFinite(+v)?Math.max(item.min,Math.min(item.max,+v)):item.value;
    }
    if(lab.id==="drift" && p.externalSource==="local") {
      for(const d of oceanFiles.get("drift")?.params.params||[])p[d.key]=input?.[d.key]??d.value;
    }
    if(lab.id==="hydro") {
      p.stationOrder=input?.stationOrder;
      p.pressureBounds=input?.pressureBounds;
    }
    return lab.calc(p,profile,secondStation);
  }}));
