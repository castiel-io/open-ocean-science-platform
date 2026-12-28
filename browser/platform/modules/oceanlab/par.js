// Keep the independent sampling grids. The display window includes the full
// light record and any deeper chlorophyll maximum. Exports retain all rows.
const radiometry=(()=>{
  let local=null;
  function result({kind,fit,gap}){
    const raw=kind==="par-local"?local?.data:parCasts[kind];
    if(!raw)throw Error("请导入光照剖面。");
    const a=JSON.parse(kernels.parProfile(raw.par.samples,raw.chla?.samples||[],raw.lat,fit,gap));
    if(!a)throw Error("请检查计算参数与数据范围");
    const date=new Date(Date.UTC(1950,0,1)+raw.juld*86400000).toISOString().slice(0,10);
    const anchor={id:raw.wmo,cycle:raw.cycle,profile:0,lat:raw.lat,lon:raw.lon,date,
      rows:a.par.map(([z,par,breakBefore],i)=>({level:raw.par.samples[i][0],z,par,breakBefore}))};
    const peak=a.chla[a.peak],zeu=a.one_percent_m;
    const limit=Math.max(1,a.par.at(-1)[0],peak?.[0]||0);
    const marks=[[zeu,"真光层下界","#ffd078"],[peak?.[0],"叶绿素最大值","#9fec87"]].filter(m=>m[0]!=null);
    const trace=(title,unit,points)=>({...chart(title,"m",unit,line(title,points)),par:true,marks,limit});
    const charts=[];
    if(a.surface!=null)charts.push({...trace("相对光照（对数轴）","%",
      a.par.map(([z,v,start])=>[z,100*v/a.surface,start])),logScale:true});
    const pigment=a.chla.filter(([z])=>z<=limit);
    if(!charts.length)charts.push(trace("光合有效辐射","µmol m⁻² s⁻¹",a.par));
    if(pigment.length)charts.push(trace("叶绿素 a","mg/m³",pigment));
    if(a.surface!=null)charts.push(trace("光合有效辐射","µmol m⁻² s⁻¹",a.par));
    const value=(name,x,u,n)=>x==null?[name,"未知",""]:metric(name,x,u,n);
    const metrics=[value("真光层深度",zeu,"m",1),value("真光层平均衰减",a.mean_kd,"m⁻¹",4),
      value("叶绿素最大值深度",peak?.[0],"m",1),value("峰值处相对光照",a.peak_percent,"%",2)];
    return {anchor,metrics,charts,source:"BGC-Argo · "+raw.wmo+" / "+raw.cycle+" · "+date+
      " · PAR "+a.par.length+" · Chl a "+a.chla.length,download:{lightProfile:{source:raw,analysis:a}}};
  }
  return {result,get local(){return local},
    install(data,file){
      const old=local;
      local={data,file};
      return ()=>{local=old};
    },
    checks({source:s,analysis:a}){
      return [s.sha256,a.status,a.fit_count,a.r2,a.surface,a.upper_kd,a.one_percent_m,a.mean_kd,
        a.peak,a.edge,a.peak_par,a.peak_percent,a.offset_m,a.par.length,a.chla.length];
    }
  };
})();
