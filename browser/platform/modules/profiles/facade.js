const finite = Number.isFinite
function clamp(x,low,high) { return Math.max(low,Math.min(x,high)) }
function within(x,low,high) { return finite(x) && x>=low && x<=high }
function number(x,fallback) {
  if(typeof x==='string' && x.trim()) x=Number(x)
  return finite(x) ? x : fallback
}
function near(lon,lat,radiusKm=20016,list=profiles) {
  if(!within(lon,-180,180)||!within(lat,-90,90)||!finite(radiusKm)||radiusKm<0) return []
  return list.filter(p=>within(p?.lat,-90,90)&&within(p?.lon,-180,180))
    .map(profile=>({profile,distanceKm:api.distance(lon,lat,profile.lon,profile.lat)}))
    .filter(p=>p.distanceKm>=0&&p.distanceKm<=radiusKm)
    .sort((a,b)=>a.distanceKm-b.distanceKm)
}
function validRows(input) {
  const rows=[]
  for(let i=0;i<input.length;i++) {
    const r=input[i]
    const level=r?.level??i
    if(!r || !Number.isInteger(level) || !within(level,0,2147483647)
       || !within(r.z,0,12000) || !within(r.p,0,10000)
       || !within(r.s,0,42) || !within(r.t,-4,42)
       || !within(r.rho,900,1200) || !within(r.c,1200,1900)) continue
    const prev=rows.at(-1)
    if(prev && (level<=prev.level || r.z<=prev.z || r.p<=prev.p)) continue
    rows.push({...r,level})
  }
  return rows
}
function defaultSettings(rows) {
  const min=rows.reduce((a,b)=>!a||b.c<a.c ? b : a,null)
  return {source:min?.z??0,angle:3,aperture:10,range:46790,receiver:Math.min(rows.at(-1)?.z??1000,1000),frequency:12,top:10,bottom:700}
}
for(const profile of profiles) {
  profile.defaults=defaultSettings(profile.rows)
  for(const r of profile.rows) r.sigma=api.sigma(r.s,r.t,r.p)
}

// Frequency supplies a nominal Thorp coefficient, in dB/km for kHz.
// The constant-speed multipath model is independent from refraction.
function nominalAbsorption(frequency) {
  const f2=frequency*frequency
  return .11*f2/(1+f2)+44*f2/(4100+f2)+.000275*f2+.003
}
function fan(angle) {
  const sign=Math.sign(angle)
  const a=Math.abs(angle)
  const outer=a<=7.5 ? a*4/3 : a*.75
  return [...new Set([angle,-angle,-sign*outer,-angle*.5,angle*.5].map(x=>Math.sign(x)*clamp(Math.abs(x),.1,10)))]
}
function metric(label,n,digits,unit,signed=false) {
  return [label,finite(n) ? (signed&&n>0?'+':'')+n.toFixed(digits) : '—',unit]
}
function analyze(profile,options={}) {
  const rows=validRows(profile?.rows||[])
  const defaults=defaultSettings(rows)
  const minDepth=rows[0]?.z??0,maxDepth=rows.at(-1)?.z??0
  const requested=number(options.source,defaults.source)
  const viable=rows.filter(row=>row.z>=.001)
  const selected=viable.reduce((a,b)=>!a||Math.abs(b.z-requested)<Math.abs(a.z-requested)?b:a,null)
  const index=selected?rows.indexOf(selected):0
  const source=rows[index]?.z??0
  const desired=number(options.angle,defaults.angle)
  const angle=(desired<0?-1:1)*clamp(Math.abs(desired),.1,10)
  const aperture=clamp(number(options.aperture,defaults.aperture),0,90)
  const range=clamp(number(options.range,defaults.range),1,100000)
  const frequency=clamp(number(options.frequency,defaults.frequency),.1,100)
  const receiver=clamp(number(options.receiver,defaults.receiver),.001,12000)
  const water=clamp(number(options.water,number(profile?.water,Math.max(4000,Math.ceil(maxDepth)+1))),1,12000)
  const top=number(options.top,defaults.top), bottom=number(options.bottom,defaults.bottom)
  const absorption=nominalAbsorption(frequency)
  const packets=new Map(),arrivals=[],stability=[]
  const raw={absorption,water,level:rows[index]?.level,valid:rows.length}
  const fields=rows.flatMap(r=>[r.level,r.z,r.t,r.s,r.rho,r.c,r.p])
  function collect(launch,x,z,time,kind) {
    if(kind==='start') packets.set(launch,{angle:launch,points:[],times:[],events:[]})
    const group=packets.get(launch)
    group.points.push([x,z,time])
    if(kind==='turn'||kind==='surface'||kind==='bottom') group.events.push({kind,x,z,time})
    else if(kind!=='start'&&kind!=='sample') Object.assign(group,{distance:x,depth:z,time,stop:kind})
  }
  function receive(image,angle,length,time,loss,surfaceHits,bottomHits,vertices) {
    const points=[],times=[]
    for(let i=0;i<vertices.length;i+=3) {
      points.push([vertices[i],vertices[i+1]])
      times.push(vertices[i+2])
    }
    arrivals.push({image,angle,length,time,loss,surfaceHits,bottomHits,
      reflections:surfaceHits+bottomHits,points,times})
  }
  if(rows.length>0) api.analyze(fields,number(profile?.lat,NaN),top,bottom,index,receiver,fan(angle),water,range,absorption,aperture,
    (key,value)=>{raw[key]=key==='higherOrdersPossible'?!!value:value},(z,n2)=>stability.push([z,n2]),collect,receive)
  const rays=[]
  for(const ray of packets.values()) {
    // Samples are emitted before events and the final endpoint. Keep the
    // latter if two coincide and sort triples before separating the times.
    const samples=ray.points.sort((a,b)=>a[0]-b[0])
    ray.points=[]
    for(let i=0;i<samples.length;i++) {
      const [x,z,t]=samples[i]
      if(i+1<samples.length && x===samples[i+1][0]) continue
      ray.points.push([x,z])
      ray.times.push(t)
    }
    if(ray.points.length>1) rays.push(ray)
  }
  rays.sort((a,b)=>a.angle-b.angle)
  const main=packets.get(angle)
  if(main) {
    raw.stop=main.stop
    raw.distance=main.distance
    raw.duration=main.time
    raw.turns=main.events.filter(e=>e.kind==='turn').length
    for(const ev of main.events) {
      if(ev.kind!=='turn') continue
      if(ev.z<source && !finite(raw.upper)) raw.upper=ev.z
      if(ev.z>source && !finite(raw.lower)) raw.lower=ev.z
    }
  }
  const acousticMetrics=[
    metric('垂直往返时长',raw.twoWay,6,'s'),
    metric('测距偏差',raw.bias,2,'m',true),
    metric('上折返点',raw.upper,1,'m'),
    metric('下折返点',raw.lower,1,'m'),
    metric('主声线传播时间',raw.duration,3,'s'),
    metric('主声线水平距离',raw.distance/1000,2,'km'),
    metric('吸收系数估计',absorption,3,'dB/km'),
    metric('匀速模型路径',raw.arrivalCount,0,'条'),
    metric('匀速最小损失',raw.bestLoss,2,'dB'),
    metric('多径时差',raw.spread*1000,1,'ms')
  ]
  const profileMetrics=[
    metric('混合层深度',raw.mld,2,'m'),
    metric('热含量 '+top+'–'+bottom+' m',raw.heatGJ,2,'GJ/m²'),
    metric('最低采样声速',raw.cMin,2,'m/s'),
    metric('最低声速层深度',raw.zMin,2,'m'),
    metric('最大温度梯度',raw.dT,4,'°C/m'),
    metric('最大盐度梯度',raw.dS,5,'g/kg/m'),
    metric('混合层下最大 N²',raw.n2*1e5,3,'10⁻⁵ s⁻²'),
    metric('有效观测层',rows.length,0,'层')
  ]
  return {rays,metrics:acousticMetrics,acousticMetrics,profileMetrics,source,angle,aperture,range,frequency,receiver,water,top,bottom,minDepth,maxDepth,raw,arrivals,stability}
}
globalThis.ProfileEngine={profiles,analyze,near,defaults:profile=>defaultSettings(validRows(profile?.rows||[]))}
