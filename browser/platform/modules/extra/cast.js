// Single casts matching cmd/profile, cmd/bottom and the 14-column Argo reference tables.
// Only use observations the table carries. ProfileEngine computes its own TEOS-10
// diagnostics when analyzing a full cast. A sound-only table never becomes a station.
;(function(){
  'use strict'
  const full='wmo,cycle,profile_index,level_index,lat,lon,p_dbar,t90_C,SP,SA_g_kg,CT_C,rho_kg_m3,sound_m_s,depth_m'
  const sound='level,depth_m,speed_m_s'
  const maxBytes=4*1024*1024
  const decimal=/^[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?$/
  function limitSize(text){
    if(typeof text!=='string'||!text||text.length>maxBytes||new TextEncoder().encode(text).length>maxBytes)
      throw Error('请选择一份 4 MiB 以内的剖面 CSV。')
  }
  function parse(text,acoustic){
    limitSize(text)
    const lines=text.replace(/^\uFEFF/,'').trimEnd().split('\n',65538)
    const header=lines[0].trimEnd()
    const complete=header===full
    if(!complete&&(!acoustic||header!==sound))throw Error(acoustic?
      '声速表头应为 level,depth_m,speed_m_s，也可使用完整的 14 列剖面。':
      header===sound?'这份表只有声速，请按声速剖面导入。':'请使用 Tethys 14 列剖面表，表头为 '+full+'。')
    if(lines.length>65537||lines.length<(acoustic?2:3))throw Error(acoustic?
      '声速表需有 1–65,536 个采样层。':'完整剖面需有 2–65,536 个采样层。')
    let station
    const rows=[]
    for(let i=1;i<lines.length;i++){
      const cells=lines[i].trimEnd().split(',',15)
      function fail(msg){throw Error('第 '+(i+1)+' 行'+msg+'。')}
      if(cells.length!==(complete?14:3))fail('列数与表头不符')
      const number=(column,label,lo,hi,integer=false)=>{
        const raw=cells[column].trim()
        const n=Number(raw)
        if(!(integer?/^\d+$/:decimal).test(raw)||!Number.isFinite(n)||n<lo||n>hi)
          fail('的'+label+'应为 '+lo+' 到 '+hi+' 之间的'+(integer?'整数':'数值'))
        return n
      }
      const index=(column,label,max=2147483647)=>number(column,label,0,max,true)
      const level=index(complete?3:0,'原始层号')
      const z=number(complete?13:1,'深度（m）',0,12000)
      const c=number(complete?12:2,'声速（m/s）',1200,1900)
      const prev=rows.at(-1)
      if(prev&&(level<=prev.level||z<=prev.z))fail('的层号与深度须同时递增')
      if(complete){
        // In acoustic mode cmd/bottom only needs a stable, nonempty cast identity.
        // It never uses the seven pressure / hydrographic columns as observations.
        if(acoustic){
          for(const k of [0,1,2,4,5])if(!cells[k].trim()||(i>1&&cells[k]!==station[k]))
            fail('缺少站位信息或包含另一条剖面')
          station??=cells
        }else{
          const id=cells[0].trim()
          if(!/^\d{5,8}$/.test(id)||+id===0)fail('的 WMO 编号需为 5–8 位数字且不能全为零')
          const cycle=index(1,'观测周期',99998),profile=index(2,'剖面序号')
          const lat=number(4,'纬度',-90,90),lon=number(5,'经度',-180,180)
          if(!station){
            station={id,wmo:id,cycle,profile,lat,lon,rows,key:[id,cycle,profile,'CSV'].join('/'),
              localCast:true,format:'csv',name:'本地剖面',date:'日期未提供'}
          }else if(id!==station.id||cycle!==station.cycle||profile!==station.profile||
              lat!==station.lat||lon!==station.lon)fail('与首行的站位、周期或剖面序号不一致')
          const p=number(6,'海压（dbar）',0,10000)
          if(prev&&p<=prev.p)fail('的海压须递增')
          const t90=number(7,'原位温度（°C）',-3,40)
          const sp=number(8,'实用盐度',0,42)
          const s=number(9,'绝对盐度（g/kg）',0,42)
          const t=number(10,'保守温度（°C）',-4,42)
          const rho=number(11,'原位密度（kg/m³）',900,1200)
          rows.push({level,z,t,s,rho,c,p,t90,sp})
          continue
        }
      }
      rows.push({level,z,c})
    }
    return acoustic?rows:station
  }
  // The --cast representation carries Absolute Salinity and Conservative
  // Temperature, but no practical salinity, in-situ temperature or Argo ID.
  function readCastText(text){
    limitSize(text)
    const parts=text.trim().split('|',65538)
    if(parts.length<3||parts.length>65537)throw Error('请在经纬度后提供 2–65,536 个采样层。')
    const bad='请按 经度,纬度|层号,海压,绝对盐度,保守温度|… 填写，层号和海压须递增。'
    for(let i=0;i<parts.length;i++){
      const fields=parts[i].split(',',5).map(s=>s.trim())
      if(fields.length!==(i?4:2)||fields.some(x=>!decimal.test(x)||!Number.isFinite(+x)))throw Error(bad)
      if(i&&(!/^\d+$/.test(fields[0])||+fields[0]>2147483647))throw Error('第 '+i+' 个采样层的原始层号无效。')
      parts[i]=fields.join(',')
    }
    const rows=[]
    let lon,lat
    const ok=CastSection(parts.join('|'),(x,y,level,p,s,t,z,rho,c,sigma)=>{
      lon=x
      lat=y
      rows.push({level,z,t,s,rho,c,p,sigma})
    })
    if(!ok||rows.length!==parts.length-1)throw Error('请核对经纬度、层号和海压顺序。海压范围 0–10000 dbar，绝对盐度 0–42 g/kg，保守温度 −4–42 °C。')
    return {id:'本地剖面',name:'本地剖面',localCast:true,format:'cast',lon,lat,rows}
  }
  globalThis.readCastText=readCastText
  globalThis.readLocalCast=text=>parse(text,false)
  globalThis.readLocalSound=text=>parse(text,true)
})();
