const range = (key,label,unit,min,max,step,value) => ({key,label,unit,min,max,step,value});
const menu = (key,label,options,value) => ({key,label,options,value});
const chart = (title,xUnit,yUnit,...series) => ({title,xUnit,yUnit,series});
const line = (name,points) => ({name,points});
const grid = (n,fn) => Array.from({length:n},(_,i)=>fn(i));
const fmt = (x,d=2) => Number.isFinite(x) ? Number(x.toFixed(d)).toFixed(d) : '—';
function compute(method,...args) {
  const result=JSON.parse(engine[method](...args));
  if (result===null) throw new RangeError("请检查计算参数与数据范围");
  return result;
}
function fitLine(points,slope) {
  const x0=points.reduce((s,[x])=>s+x,0)/points.length;
  const y0=points.reduce((s,[,y])=>s+y,0)/points.length;
  return {...line('线性趋势',[points[0],points.at(-1)].map(([x])=>[x,y0+(x-x0)*slope])),reference:true};
}
const waves={
  id:'waves',name:'波浪变形',source:'规则波算例 · 从水深 200 m 处垂直入射，无流、无耗散。',
  params:[range('period','周期','s',4,18,1,10),range('height','初始波高','m',0.05,0.30,0.01,0.1),range('depth','目标水深','m',5,150,1,20)],
  calc({period,height,depth}){
    const trace=grid(81,i=>{
      const z=depth+(200-depth)*i/80;
      return {z,...compute('wave',period,height,z)};
    });
    const w=trace[0];
    const dataLine=(name,key)=>line(name,trace.map(r=>[r.z,r[key]]));
    return {
      wave:{period,depth,height:w.height,wavelength:w.wavelength,phase:w.phase,group:w.group,flux:w.flux},
      metrics:[['目标波高',fmt(w.height,3),'m'],['波长',fmt(w.wavelength),'m'],['相速',fmt(w.phase),'m/s'],['群速',fmt(w.group),'m/s'],['能量通量',fmt(w.flux),'W/m']],
      charts:[chart('波高随水深变化','m','m',dataLine('波高','height')),
        chart('相速与群速','m','m/s',dataLine('相速','phase'),dataLine('群速','group'))]
    };
  }
};

const stations=[[8724580,'基韦斯特'],[9447130,'西雅图'],[8518750,'纽约炮台公园'],[1612340,'檀香山']];
const tides={
  id:'tides',name:'潮汐预报',source:'NOAA CO-OPS · 2024 年 3 月 1–7 日 UTC 回测，基准 MLLW。仅统计合格读数，不用于航行。',
  params:[menu('station','观测站',stations,8724580),range('days','拟合时长','天',30,60,1,60),menu('terms','分潮模型',[[7,'7 分潮'],[12,'12 分潮']],7)],
  calc({station,days,terms}){
    const z=data.tide[station], r=compute('tide',z.map(x=>x??-999),days,+terms);
    const obs=z.slice(1440).map((v,i)=>[i,v]).filter(([,v])=>v!=null);
    const pred=r.predicted.map((v,i)=>[i,v]);
    return {metrics:[['有效时数',String(r.n),'h'],['均方根误差',fmt(r.rmse,3),'m'],['平均偏差',fmt(r.bias,3),'m'],['平均绝对误差',fmt(r.mae,3),'m']],
      charts:[chart('逐时水位','h','m',line('实测',obs),line('预报',pred)),
        chart('预报偏差','h','m',line('预报减实测',obs.map(([i,v])=>[i,r.predicted[i]-v])))]};
  }
};

let runOffset, cycle, dates;
const extremes=new Map();
function climateData(offset){
  if(!runOffset){
    dates=data.sst.map((v,i)=>new Date(Date.UTC(1985,0,1+i)).toISOString().slice(0,10));
    const first=dates.indexOf('2015-01-01');
    const rows=dates.map((d,i)=>d+','+data.sst[i].toFixed(4));
    const csv=values=>'date,sst_c\n'+values.join('\n');
    if(!engine.cycle(csv(rows.slice(0,first)),csv(rows.slice(first)),(thresholds,fn)=>{
      cycle=JSON.parse(thresholds);
      runOffset=fn;
    })) throw new RangeError("SST reference unavailable");
  }
  if(!extremes.has(offset)) extremes.set(offset,JSON.parse(runOffset(offset)));
  return extremes.get(offset);
}
const climate={
  id:'climate',name:'海洋热浪',source:'NOAA CRW · 佛罗里达群岛 SST@90th_HS，基准 1985–2014。非零温差模拟研究期整体升降温。',
  params:[range('year','观测年份','年',2015,2025,1,2023),range('offset','模拟温差','°C',-2,2,0.1,0)],
  calc({year,offset}){
    const annual=climateData(+offset), r=annual[year-2015];
    const first=dates.indexOf(year+'-01-01');
    const rows=grid(r.valid_days,i=>{
      const leap=r.valid_days===366;
      const normal=leap&&i===59?cycle[58].map((x,k)=>(x+cycle[59][k])/2):cycle[i-(leap&&i>59?1:0)];
      return [i+1,data.sst[first+i]+Number(offset),...normal];
    });
    const daily=(name,k)=>line(name,rows.map(x=>[x[0],x[k]]));
    const days=(name,k)=>line(name,annual.map(a=>[a.year,a[k].event_days]));
    return {metrics:[['热浪起数',String(r.heat.starts),'次'],['热浪日数',String(r.heat.event_days),'天'],['冷事件日数',String(r.cold.event_days),'天'],['最高海温',fmt(Math.max(...rows.map(a=>a[1]))),'°C']],
      charts:[chart(year+' 年逐日海温','年内日','°C',daily(+offset?'模拟海温':'海温',1),daily('90% 阈值',3),daily('10% 阈值',4)),
        chart('年度事件天数','年','天',days('热浪','heat'),days('冷事件','cold'))]};
  }
};

let phases;
const enso={
  id:'enso',name:'厄尔尼诺与拉尼娜',source:'NOAA CPC · ONI / RONI v6。按连续至少五个滑动季达到 ±0.5 °C 识别冷暖段。',
  params:[menu('index','气候指数',[[0,'ONI'],[1,'RONI']],0),range('start','起始年份','年',1950,2016,1,2016),range('span','时长','年',4,10,1,10)],
  calc({start,span,index}){
    phases??=data.enso.map(values=>compute('phase',values.join(',')));
    const begin=(start-1950)*12, finish=begin+span*12, label=+index?'RONI':'ONI';
    const series=data.enso[index].slice(begin,finish), ph=phases[index].slice(begin,finish);
    const coords=values=>values.map((v,i)=>[Number(start)+i/12,v]);
    return {metrics:[['暖季',String(ph.filter(v=>v>0).length),'季'],['冷季',String(ph.filter(v=>v<0).length),'季'],
      ['指数峰值',fmt(Math.max(...series),1),'°C'],['指数谷值',fmt(Math.min(...series),1),'°C']],
      charts:[chart('三个月滑动季指数','年','°C',line(label,coords(series)),
        line('暖阈值',[[+start,.5],[+start+span-1/12,.5]]),line('冷阈值',[[+start,-.5],[+start+span-1/12,-.5]])),
        chart('冷暖阶段','年','',line('暖 +1 · 冷 −1',coords(ph)))]};
  }
};

const heat={
  id:'heat',name:'海洋热含量',source:'NOAA NCEI · 年度热含量异常，1 ZJ = 10²¹ J。两层范围重叠。',
  params:[menu('region','海域',[[0,'全球'],[1,'北半球'],[2,'南半球']],0),menu('layer','水层',[[700,'0–700 m'],[2000,'0–2,000 m']],2000),range('start','起始年份','年',2005,2020,1,2005)],
  calc({start,layer,region}){
    const tables=data.heat.map(s=>{
      const [head,...rows]=s.trim().split('\n');
      return [head,...rows.filter(r=>parseInt(r,10)>=start)].join('\n');
    });
    const [summary,...years]=compute('series',...tables), key=['world','north','south'][region];
    const stat=summary.layers.find(t=>t.bottom_m===+layer).common[key];
    const trace=years.filter(r=>r.bottom_m===+layer);
    const points=trace.map(r=>[r.year,r[key+'_zj']]);
    return {metrics:[['2025 年异常',fmt(points.at(-1)[1]),'ZJ'],['首末变化',fmt(stat.change_zj),'ZJ'],['线性趋势',fmt(stat.slope_zj_year),'ZJ/年'],['观测年数',String(trace.length),'年']],
      charts:[chart('热含量异常','年','ZJ',line('年度值',points),fitLine(points,stat.slope_zj_year)),
        chart('年度标准误','年','ZJ',line('标准误',trace.map(r=>[r.year,r[key+'_se_zj']])))]};
  }
};

const offshore={
  id:'offshore',name:'海上能源',source:'合成双频带波谱 · 周期 5 s 与 10 s，有效波高 2 m。估计资源通量，未计装置损失。',
  params:[range('wind','风速','m/s',0,35,1,10),range('depth','水深','m',20,200,5,50),range('share','长周期占比','%',0,100,5,75)],
  calc({wind,depth,share}){
    const p=compute('power',wind,depth,share/100);
    const ratio=grid(21,i=>compute('power',wind,depth,i/20));
    return {metrics:[['风功率密度',fmt(p.wind,1),'W/m²'],['有限水深能流',fmt(p.finite),'kW/m'],['深水近似',fmt(p.deep),'kW/m'],['相对差值',fmt(100*(p.finite/p.deep-1),1),'%']],
      charts:[chart('长周期占比与能流','%','kW/m',line('有限水深',ratio.map((r,i)=>[5*i,r.finite])),line('深水',ratio.map((r,i)=>[5*i,r.deep]))),
       chart('风速与功率密度','m/s','W/m²',line('功率密度',grid(36,i=>[i,compute('power',i,depth,share/100).wind])))]};
  }
};

const seaice={
  id:'seaice',name:'极地海冰',source:'NSIDC Sea Ice Index v4 · 同月比较，基准 1981–2010，缺测值不参与统计。',
  params:[menu('region','极区',[[0,'北极'],[1,'南极']],0),range('month','月份','月',1,12,1,9),menu('quantity','指标',[[0,'海冰范围'],[1,'海冰面积']],0)],
  calc({region,month,quantity}){
    const key=+quantity?'area':'extent', title=+quantity?'面积':'范围';
    const [summary,...rows]=compute('ice',data.ice[(+region?'S_':'N_')+String(month).padStart(2,'0')]);
    const r=summary.periods[0][key];
    const valid=rows.filter(x=>x[key+'_mkm2']!=null);
    const points=valid.map(x=>[x.year,x[key+'_mkm2']]);
    return {metrics:[['基准均值',fmt(r.baseline_mkm2),'百万 km²'],['最小值',fmt(r.minimum_mkm2),'百万 km²'],['最小值年份',String(r.minimum_year),'年'],['相对趋势',fmt(r.trend_pct_per_decade),'%/十年']],
      charts:[chart(month+' 月海冰'+title,'年','百万 km²',line(title,points),fitLine(points,r.trend_mkm2_per_decade/10)),
        chart('相对基准变化','年','%',line('距平',valid.map(x=>[x.year,x[key+'_anomaly_pct']])))]};
  }
};

const sealevel={
  id:'sealevel',name:'全球海平面',source:'去除年周期。Altimetry data are provided by the NOAA Laboratory for Satellite Altimetry.',
  params:[range('start','起始年份','年',1993,2015,1,1993),menu('base','参考期',[[1993,'1993–2002'],[2003,'2003–2012'],[2013,'2013–2022'],[0,'1993–2012']],0)],
  calc({start,base}){
    const [ref]=compute('levels',data.levels,1993,+base||1993,+base?+base+9:2012);
    const [r,...rows]=compute('levels',data.levels,+start,+start,2024);
    const points=rows.filter(x=>x.level_mm!=null).map(x=>[x.year,x.level_mm-ref.baseline_mm]);
    const change=points.slice(1).map(([year,v],i)=>[year,v-points[i][1]]);
    return {metrics:[['累计变化',fmt(r.change_mm),'mm'],['线性趋势',fmt(r.linear_mm_per_year),'mm/年'],['拟合加速度',fmt(r.quadratic_acceleration_mm_per_year2,3),'mm/年²'],['2024 年距平',fmt(points.at(-1)[1]),'mm']],
      charts:[chart('相对参考期的海平面','年','mm',line('年均距平',points),fitLine(points,r.linear_mm_per_year)),
        chart('年际变化','年','mm',line('比上年',change))]};
  }
};

globalThis.earthLabs=[waves,tides,climate,enso,heat,offshore,seaice,sealevel];
