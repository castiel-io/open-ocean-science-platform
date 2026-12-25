// Aggregate the same spatial support each year. A partial cell set must
// never be silently renormalized into a different "regional" mean.
const RegionalStats=(()=>{
  const finite=Number.isFinite
  const mean=a=>a.length?a.reduce((s,x)=>s+x,0)/a.length:null
  const variables=['anomaly','t90','t','s','rho','sigma','c']
  const area=([west,south,east,north])=>{
    const rad=Math.PI/180
    return 6371**2*(east-west)*rad*(Math.sin(north*rad)-Math.sin(south*rad))
  }
  function bracket(axis,x){
    if(!finite(x)||x<axis[0]||x>axis.at(-1))return []
    let i=0
    while(axis[i]<x)i++
    if(axis[i]===x)return [[i,1]]
    const f=(x-axis[i-1])/(axis[i]-axis[i-1])
    return [[i-1,1-f],[i,f]]
  }
  function normal(grid,lon,lat,z){
    const xs=bracket(grid.lon,lon),ys=bracket(grid.lat,lat),zs=bracket(grid.z,z)
    if(!xs.length||!ys.length||!zs.length)return null
    let t=0
    for(const [k,w] of zs)for(const [j,v] of ys)for(const [i,u] of xs){
      const a=grid.t[k][j][i]
      if(!finite(a))return null
      t+=a*w*v*u
    }
    return t
  }
  function prepare(data,grid){
    for(const cast of data.casts)for(const l of cast.levels){
      if(!l)continue
      l.normal=normal(grid,cast.lon,cast.lat,l.z)
      l.anomaly=finite(l.normal)&&finite(l.t90)?l.t90-l.normal:null
    }
    return data
  }
  function annual(data,pressure,field){
    const index=data.pressures.indexOf(pressure)
    if(index<0||!variables.includes(field))throw Error('invalid')
    const [first,last]=data.years
    const cells=data.cells.map(c=>({...c,area_km2:area(c.bounds)}))
    const fullArea=cells.reduce((s,c)=>s+c.area_km2,0)
    const byYear=Array.from({length:last-first+1},(_,i)=>({year:first+i,
      cells:cells.map(c=>({...c,indices:[],values:[]})),observations:[]}))
    for(const item of data.coverage){
      const cell=byYear[item.year-first].cells[item.cell]
      Object.assign(cell,{candidates:item.candidates,profiles:item.profiles})
    }
    for(const [i,cast] of data.casts.entries()){
      const y=byYear[+cast.date.slice(0,4)-first],cell=y.cells[cast.cell]
      const l=cast.levels[index],v=l?.[field]??null
      cell.indices.push(i)
      if(finite(v))cell.values.push(v)
      y.observations.push({i,value:v})
    }
    for(const y of byYear){
      y.count=0;y.covered=0;y.profile_count=0
      let sum=0
      for(const c of y.cells){
        c.n=c.values.length
        c.mean=mean(c.values)
        c.per_100000_km2=c.n*1e5/c.area_km2
        y.count+=c.n;y.profile_count+=c.profiles
        if(c.n){y.covered++;sum+=c.area_km2*c.mean}
        delete c.values
      }
      y.mean=y.covered===cells.length?sum/fullArea:null
      y.per_100000_km2=y.count*1e5/fullArea
    }
    return byYear
  }
  function validate(data,o){
    const {start,end,from,to,pressure,field}=o
    if(![start,end,from,to].every(Number.isInteger)||start<data.years[0]||end<start||
      from<=end||to<from||to>data.years[1]||!variables.includes(field)||!data.pressures.includes(pressure))throw Error('invalid')
  }
  function compare(data,options,years){
    validate(data,options)
    const {start,end,from,to,field,pressure}=options
    years??=annual(data,pressure,field)
    function period(a,b){
      const span=years.filter(y=>y.year>=a&&y.year<=b)
      const full=span.filter(y=>finite(y.mean))
      return {start:a,end:b,mean:mean(full.map(y=>y.mean)),used:full.length,
        missing:span.filter(y=>!finite(y.mean)).map(y=>y.year),
        casts_used:full.reduce((s,y)=>s+y.count,0),
        casts_valid:span.reduce((s,y)=>s+y.count,0)}
    }
    const early=period(start,end),late=period(from,to)
    const delta=early.used&&late.used?late.mean-early.mean:null
    return {early,late,delta,years}
  }
  return {variables,prepare,normal,annual,compare,validate}
})()
