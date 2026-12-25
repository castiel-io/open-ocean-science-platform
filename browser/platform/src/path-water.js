// Surface arc length and positive-down depth in metres. Never rescale a
// surveyed leg to another pair of stations, even if the float IDs match.
const PathWater=(()=>{
  const match=(s,p)=>Math.abs(GeoFrame.longitude(s.lon-p[0]))<1e-7&&Math.abs(s.lat-p[1])<1e-7
  function fixed(a,b){
    for(const leg of pathRelief.legs){
      if(Math.abs(leg.km-b.leg_km)>.00001)continue
      if(match(a,leg.a)&&match(b,leg.b))return leg.depths
      if(match(b,leg.a)&&match(a,leg.b))return leg.depths.slice().reverse()
    }
  }
  // An unpinned track can only use the bundled coarse, quantized ETOPO1
  // grid. Interpolate between pixel centres. Treat shore cells conservatively.
  function coarse(lon,lat){
    const x=(lon+180)*4096/360-.5,y=clamp((90-lat)*2048/180-.5,0,2047)
    const i=Math.floor(x),j=Math.floor(y)
    const at=(u,v)=>-bathy((u+.5)*360/4096-180,90-(v+.5)*180/2048)
    const a=at(i,j),b=at(i+1,j),c=at(i,j+1),d=at(i+1,j+1)
    if(Math.min(a,b,c,d)<=0)return 0
    const left=a+(c-a)*(y-j),right=b+(d-b)*(y-j)
    return left+(right-left)*(x-i)
  }
  function sampleLeg(a,b){
    const rad=a.lat*Math.PI/180,[x,,z]=GeoFrame.normal(b,a.lon,rad)
    const azimuth=Math.atan2(x,-z)*180/Math.PI
    const n=Math.ceil(b.leg_km/.45)
    return Array.from({length:n+1},(_,i)=>{
      const {eastKm,northKm}=GeoFrame.along(azimuth,b.leg_km*i/n)
      const p=GeoFrame.position(a.lon,a.lat,eastKm,northKm)
      return coarse(p.lon,p.lat)
    })
  }
  function setup(line,origins,slope){
    let {sites,km,coverage}=line
    const bed=[],models=[]
    if(slope){
      const p=sites[0],g=localMap(p)
      if(!g)throw Error('缺少陆坡地形。')
      km=20
      const end=GeoFrame.position(p.lon,p.lat,km,0)
      const target={...end,link:'local',distance_km:km,leg_km:km,rows:p.rows}
      sites=[p,target];coverage=[p.spans];origins=origins.slice(0,1)
      for(let i=0;i<=160;i++)bed.push([125*i,GeoFrame.depth(g,i/8,0)])
      models.push({source:pathRelief.source,datum:pathRelief.datum,station:p.wmo,azimuth_deg:90,samples:161})
    }else{
      if(new Set(sites.map(s=>s.wmo)).size!==sites.length||sites.some((s,i)=>i&&s.link!=='local')||
        line.total.time_span_h>24||sites.some(s=>s.position_qc!==1||s.time_qc!==1))
        throw Error('请选择不同浮标，定位和时间质控须为 1，相邻站距 1–500 km，全线时差不超过 24 小时。')
      if(km>1000)throw Error('请将声学测线缩短至 1000 km 以内。')
      if(coverage.some(c=>!c.length))throw Error('无共同连续水层')
      for(let i=1;i<sites.length;i++){
        const a=sites[i-1],b=sites[i],track=fixed(a,b)
        const z=track||sampleLeg(a,b)
        models.push({source:track?pathRelief.source:'NOAA ETOPO1 · 4096 × 2048',samples:z.length,
          datum:track?pathRelief.datum:'coarse relief, m positive down',coarse:!track})
        // Use the shallower of two estimates at a resolution change.
        if(bed.length)bed.at(-1)[1]=Math.min(z[0],bed.at(-1)[1])
        for(let j=bed.length?1:0;j<z.length;j++){
          const km=j===z.length-1?b.distance_km:a.distance_km+b.leg_km*j/(z.length-1)
          bed.push([km*1000,z[j]])
        }
      }
    }
    const casts=sites.map(s=>({x:s.distance_km*1000,rows:s.rows}))
    const columns=casts.map(({x,rows})=>({x,rows:rows.map(({level,z,c,gap})=>({level,z,c,gap}))}))
    return {sites,km,coverage,active:0,origins,bed,models,casts,columns,slope}
  }
  return {setup}
})()
