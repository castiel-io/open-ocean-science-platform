// Fixed distance/depth axes. A cached raster and two static polylines are
// independent of the live, travel-time-indexed cursor.
const PathView=(()=>{
  let observer,position
  const gradient=['#132b53','#125477','#147f91','#31a9a4','#d69954','#c9553a']
  function field(env){
    let lo=Infinity,hi=-Infinity
    for(const {rows} of env.casts)for(const {c} of rows){lo=Math.min(lo,c);hi=Math.max(hi,c)}
    return [Math.floor(lo),Math.max(Math.ceil(hi),Math.floor(lo)+1)]
  }
  function feature(result){
    const e=result.propagation,[lo,hi]=field(e)
    el('showFeature').textContent='展开主图 · 声速与路径'
    el('feature').innerHTML='<div class="row"><h2>声速与路径</h2><span class="readout" id="readout"></span>'+
      '<button type="button" class="square" data-act="fold-chart" aria-label="收起主图" title="收起主图">'+ico('close')+'</button></div>'+
      '<div id="rayPlot"><canvas id="rayField" aria-label="横轴为沿测线距离，纵轴为深度。用下方回放条查看声线。"></canvas><i id="rayDot" hidden></i></div>'+
      '<div class="lineKey trackLegend"><span>'+lo+'</span><i></i><span>'+hi+' m/s</span>'+
      '<span class="solidRay">'+(e.slope?'陆坡声线':'沿程声线')+'</span>'+'<span class="dashRay">'+(e.slope?'平底对照':'首站对照')+'</span>'+
      '<span>暗区缺测 · 灰色海床</span></div>'
  }
  function paint(c,result){
    const e=result.propagation,{params,propagation:r}=result.download
    const W=c.clientWidth,H=c.clientHeight,d=Math.min(2,devicePixelRatio)
    if(!W||!H)return
    c.width=Math.round(W*d);c.height=Math.round(H*d)
    const b=c.getContext('2d')
    b.scale(d,d)
    const L=W<500?39:54,R=W-27,T=18,B=H-23,w=R-L,h=B-T
    const range=params.range,bed=[]
    for(const [x,z] of e.bed){
      if(x>range){
        const [last,u]=bed.at(-1)
        if(last<range)bed.push([range,u+(z-u)*(range-last)/(x-last)])
        break
      }
      bed.push([x,z])
    }
    const bottom=Math.max(10,...bed.map(p=>p[1]))*1.06
    const X=x=>L+w*x/range,Y=z=>T+h*z/bottom
    const [low,high]=field(e)
    function ramp(v){
      const a=clamp((v-low)/(high-low),0,1)*(gradient.length-1),i=Math.min(Math.floor(a),gradient.length-2)
      const rgb=[1,3,5].map(k=>{
        const byte=j=>parseInt(gradient[j].slice(k,k+2),16)
        return Math.round(byte(i)+(a-i)*(byte(i+1)-byte(i)))
      })
      return 'rgb('+rgb.join(',')+')'
    }
    b.fillStyle='#051020';b.fillRect(L,T,w,h)
    b.save();b.beginPath();b.rect(L,T,w,h);b.clip()
    const n=Math.ceil(h*d),dy=h/n
    const columns=e.casts.map(({rows})=>{
      const values=new Float64Array(n).fill(NaN)
      for(let j=0,k=1;j<n;j++){
        const z=bottom*(j+.5)/n
        while(k<rows.length&&rows[k].z<z)k++
        const a=rows[k-1],s=rows[k]
        if(s&&!s.gap&&a.z<=z)values[j]=a.c+(s.c-a.c)*(z-a.z)/(s.z-a.z)
      }
      return values
    })
    for(let i=1;i<columns.length;i++){
      const x0=X(e.casts[i-1].x),x1=X(e.casts[i].x)
      if(x0>=R)break
      for(let j=0;j<n;j++){
        const a=columns[i-1][j],v=columns[i][j]
        if(!Number.isFinite(a+v))continue
        const g=b.createLinearGradient(x0,0,x1,0)
        for(let k=0;k<=4;k++)g.addColorStop(k/4,ramp(a+(v-a)*k/4))
        b.fillStyle=g;b.fillRect(x0,T+j*dy,x1-x0,dy+.25)
      }
    }
    b.beginPath()
    for(const [x,z] of bed)b.lineTo(X(x),Y(Math.max(0,z)))
    b.strokeStyle='#a5bbc5';b.lineWidth=1.6;b.stroke()
    b.lineTo(R,B);b.lineTo(L,B);b.closePath()
    const shade=b.createLinearGradient(0,T,0,B)
    shade.addColorStop(0,'#778590');shade.addColorStop(1,'#344251');b.fillStyle=shade;b.fill()
    b.restore()
    b.fillStyle='#e0f1fa';b.font='11px "Segoe UI",sans-serif';b.textAlign='right'
    const ticks=Math.max(2,Math.min(6,Math.floor(h/34)))
    for(let i=0;i<=ticks;i++){
      const y=T+h*i/ticks
      b.fillText(i?fmt(bottom*i/ticks,0):'0 m',L-7,y+3)
      b.fillStyle='#d6ecff24';b.fillRect(L,y,w,1);b.fillStyle='#e0f1fa'
    }
    b.textAlign='center'
    const count=Math.max(2,Math.min(7,Math.floor(w/80)))
    for(let i=0;i<=count;i++){
      const x=L+w*i/count
      b.fillText(i?fmt(range*i/count/1000,range<1000?3:2):'0 km',x,B+16)
      b.fillStyle='#d6ecff24';b.fillRect(x,T,1,h);b.fillStyle='#e0f1fa'
    }
    let last=-100
    for(const s of e.sites){
      const x=X(s.distance_km*1000)
      if(x>R+1e-6||!s.wmo)continue
      b.fillStyle='#a3deef66';b.fillRect(x,T,1,h)
      if(x-last<61)continue
      b.fillStyle='#d4ecf9';b.fillText(s.wmo,Math.min(x,W-26),T-7);last=x
    }
    function path(p,reference){
      if(!p?.points.length)return
      b.beginPath()
      for(const [x,z] of p.points)b.lineTo(X(x),Y(z))
      b.lineJoin='round';b.setLineDash(reference?[5,4]:[])
      b.strokeStyle='#001325c9';b.lineWidth=reference?3:4;b.stroke()
      b.strokeStyle=reference?'#fff':'#ffe17a';b.lineWidth=reference?1.4:2.2;b.stroke();b.setLineDash([])
      for(const {x,z} of p.events){
        b.beginPath();b.arc(X(x),Y(z),4,0,Math.PI*2);b.fillStyle='#ff9558';b.fill()
      }
    }
    path(r.reference,true);path(r.variable,false)
    position=(x,z)=>'translate('+X(x)+'px,'+Y(z)+'px)'
    syncTimeline()
  }
  function attach(result){
    observer?.disconnect();position=null
    if(!result?.propagation)return
    const c=el('rayField')
    observer=new ResizeObserver(()=>{if(c.isConnected)paint(c,result)})
    observer.observe(c)
  }
  // Interpolate CT and SA for the cursor in the same adjacent cells as
  // sound speed. These diagnostics do not feed back into the integrator.
  function values(e,x,z){
    let i=1
    while(e.casts[i].x<x&&i<e.casts.length-1)i++
    const a=e.casts[i-1],b=e.casts[i]
    function at(rows){
      let lo=0,hi=rows.length-1
      while(hi-lo>1){const m=(lo+hi)>>1;if(rows[m].z<z)lo=m;else hi=m}
      const p=rows[lo],q=rows[hi]
      if(p.z===z)return [p.t,p.s]
      if(q.z===z)return [q.t,q.s]
      if(q.gap||z<p.z||z>q.z)return null
      return ['t','s'].map(k=>p[k]+(q[k]-p[k])*(z-p.z)/(q.z-p.z))
    }
    const l=at(a.rows),r=at(b.rows)
    if(x===a.x)return l
    if(x===b.x)return r
    return l&&r?l.map((v,j)=>v+(r[j]-v)*(x-a.x)/(b.x-a.x)):null
  }
  function timeline(t,v,u,r){
    const {points,times,speeds}=r.variable
    if(t)t.textContent='声线传播'
    if(!points.length){if(!v)return;v.textContent='—';el('readout').textContent='—';el('rayWater').textContent='—';return}
    const time=times.at(-1)*u
    let i=0,j=times.length-1
    while(j>i+1){const k=(i+j)>>1;if(times[k]<=time)i=k;else j=k}
    const f=(time-times[i])/(times[j]-times[i]||1)
    const mix=(a,b)=>a+(b-a)*f
    const x=mix(points[i][0],points[j][0]),z=mix(points[i][1],points[j][1])
    if(motion?.route)motion.along=x
    if(position){
      const dot=el('rayDot')
      dot.hidden=false;dot.style.transform=position(x,z)
    }
    // Keep the dot and the globe in lockstep with the render clock.
    // Text, the scrubber and interpolated diagnostics refresh separately.
    if(!t)return
    v.textContent=fmt(time,3)+' s'
    el('readout').textContent=fmt(x/1000,2)+' km · '+fmt(z,1)+' m · '+fmt(mix(speeds[i],speeds[j]),1)+' m/s'
    const [ct,sa]=values(result.propagation,x,z)||[]
    const live=el('rayWater')
    if(live){
      if(!live.firstChild)live.innerHTML=datatitle('保守温度','—')+datatitle('绝对盐度','—')
      live.firstChild.lastChild.textContent=ct==null?'—':fmt(ct,3)+' °C'
      live.lastChild.lastChild.textContent=sa==null?'—':fmt(sa,3)+' g/kg'
    }
  }
  return {feature,attach,timeline}
})()
