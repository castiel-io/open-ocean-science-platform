const el=id=>document.getElementById(id)
const esc=s=>String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]))
const icons={
 globe:'M22 12a10 10 0 1 1-20 0a10 10 0 1 1 20 0M2 12h20M12 2q-9 10 0 20q9-10 0-20',
 box:'M12 2 2 7v10l10 5 10-5V7L12 2M2 7l10 5 10-5M12 12v10M7 4.5l10 5',
 left:'M3 4h18v16H3zM9 4v16m8-11-3 3 3 3',right:'M3 4h18v16H3zM15 4v16M7 9l3 3-3 3',
 reset:'M3 10a9 9 0 1 1 1 7M3 4v6h6',replay:'M5 5v14M19 5 8 12l11 7z',
 play:'M6 4v16l13-8z',pause:'M8 5v14M16 5v14',
 wide:'M3 9V3h6m6 0h6v6m0 6v6h-6M9 21H3v-6',
 upload:'M12 16V3m-5 5 5-5 5 5M3 15v5h18v-5',
 export:'M12 3v12m-5-5 5 5 5-5M3 16v5h18v-5',
 file:'M5 2h9l5 5v15H5zM14 2v6h5M9 13h6m-6 4h6',
 pin:'M20 10c0 5-8 12-8 12S4 15 4 10a8 8 0 0 1 16 0M15 10a3 3 0 1 1-6 0a3 3 0 1 1 6 0',
 profile:'M5 4v16h16M8 5q11 3 3 7t8 5M2 8h3m-3 6h3',
 sound:'M2 10v4m4-8v12m4-16v20m4-15v10m4-12v14m4-9v4',
 wave:'M2 6q3-4 10 0t10 0M2 12q3-4 10 0t10 0M2 18q3-4 10 0t10 0',
 temp:'M9 14V5a3 3 0 0 1 6 0v9a5 5 0 1 1-6 0M12 10v8M18 5h3m-3 4h2',
 leaf:'M5 19C-2 4 16 7 21 2c0 13-4 21-16 17Zm-3 3 13-12',
 data:'M3 5a9 3 0 1 1 18 0a9 3 0 1 1-18 0v14a9 3 0 0 0 18 0V5M3 12a9 3 0 0 0 18 0',
 layers:'M12 2 2 7l10 5 10-5-10-5M2 12l10 5 10-5M2 17l10 5 10-5',
 tune:'M3 6h4m4 0h10M7 4v4h4V4zM3 17h10m4 0h4m-8-2v4h4v-4z',
 chart:'M3 19h18M4 15l5-6 4 3 7-8m-5 0h5v5',close:'M5 5l14 14M5 19 19 5',
 compass:'M4 20 10 10 20 4l-6 10-10 6M10 10l4 4M12 2a10 10 0 1 1 0 20a10 10 0 1 1 0-20'
}
const ico=name=>'<i><svg viewBox="0 0 24 24" class="icon" fill="'+(name==='play'?'currentColor':'none')+'" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round" stroke-width="'+(name==='pause'?4:1.7)+'" aria-hidden="true"><path d="'+icons[name]+'"/></svg></i>'
const fmt=(n,d=2)=>Number.isFinite(n)?String(+n.toFixed(d)):'—'
const colors=['#59e1da','#ffb86b','#77aeff','#d79bff','#ffe17c','#92d9fe','#f085aa']
const unit=u=>u?' '+u:''
const plots=[]
// Pre-index long sorted series once. Keep the original order on loops and tracks.
const orderedSeries=new WeakMap()
function firstAtOrAfter(a,x){
  if(a.length<64)return a.findIndex(p=>p[0]>=x)
  if(!orderedSeries.has(a))orderedSeries.set(a,a.every((p,i)=>Number.isFinite(p[0])&&(!i||p[0]>=a[i-1][0])))
  if(!orderedSeries.get(a))return a.findIndex(p=>p[0]>=x)
  let l=0,r=a.length
  while(l<r){const m=(l+r)>>>1;if(a[m][0]<x)l=m+1;else r=m}
  return l===a.length?-1:l
}
function chart(c,big=false){
  const id=plots.length, W=big?(mobile.matches?Math.max(408,stage.clientWidth-10):700):264,H=big?276:148,L=big?62:39,T=12,R=big?24:13,B=26
  const series=c.series.map((s,i)=>({...s,color:s.color||colors[i%colors.length],points:s.points.filter(p=>p&&Number.isFinite(p[0])&&Number.isFinite(p[1]))})).filter(s=>s.points.length)
  if(!series.length)return '<p class="hint">此范围无连续的有效数据</p>'
  const points=series.flatMap(s=>s.points)
  let xmin=Infinity,xmax=-Infinity,ymin=Infinity,ymax=-Infinity
  for(const [x,y] of points){xmin=Math.min(x,xmin);xmax=Math.max(x,xmax);ymin=Math.min(y,ymin);ymax=Math.max(y,ymax)}
  const wave=modePeriod>0&&c===result.charts[0]
  if(wave){ymin=-1;ymax=1}
  if(c.par){xmin=0;xmax=c.limit}
  if(c.logScale){
    ymin=Math.floor(Math.log10(ymin))
    ymax=Math.max(ymin+1,Math.ceil(Math.log10(ymax)))
  }
  if(xmin===xmax){xmin-=.5;xmax+=.5}
  if(ymin===ymax){ymin-=.5;ymax+=.5}
  if(c.depth)ymin=Math.min(ymin,0)
  const X=v=>L+(v-xmin)/(xmax-xmin)*(W-L-R),Y=v=>T+(c.depth?(v-ymin):(ymax-(c.logScale?Math.log10(v):v)))/(ymax-ymin)*(H-T-B)
  let html='',keys=''
  if(c.oxygen)for(const [top,bottom] of c.bands){
    html+='<rect x="'+X(top)+'" y="'+T+'" width="'+Math.max(.9,X(bottom)-X(top))+'" height="'+(H-B-T)+'" fill="#ff9f43" opacity=".15"/>'
  }
  const ticks=big&&!mobile.matches?6:3
  function tick(n,step){
    if(Math.abs(n)>=1e5||Math.abs(n)>0&&Math.abs(n)<.001)return n.toExponential(1)
    return fmt(n,step>=20?0:step>=2?1:step>=.1?2:4)
  }
  for(let j=0;j<=ticks;j++){
    const v=xmin+j/ticks*(xmax-xmin),x=X(v)
    html+='<line class="grid" x1="'+x+'" x2="'+x+'" y1="'+T+'" y2="'+(H-B)+'"/><text x="'+x+'" y="'+(H-8)+'" text-anchor="'+(j===ticks?'end':j===0?'start':'middle')+'">'+esc(c.xTick?c.xTick(v):c.xUnit==='年'?yearLabel(v):tick(v,(xmax-xmin)/ticks))+'</text>'
  }
  const ny=c.logScale?Math.min(6,ymax-ymin):4
  for(let j=0;j<=ny;j++){
    const raw=ymin+j/ny*(ymax-ymin),v=c.logScale?10**raw:raw,y=Y(v)
    html+='<line class="grid" x1="'+L+'" x2="'+(W-R)+'" y1="'+y+'" y2="'+y+'"/><text x="'+(L-5)+'" y="'+(y+3)+'" text-anchor="end">'+tick(v,(ymax-ymin)/4)+'</text>'
  }
  for(const s of series){
    let path='',prev=null
    for(const a of s.points){
      const gap=prev&&(a[2]===true||!s.reference&&c.gap&&Math.abs(a[0]-prev[0])>c.gap||c.depth&&a[1]-prev[1]>100&&c.observed)
      path+=(!prev||gap?'M':'L')+X(a[0]).toFixed(2)+' '+Y(a[1]).toFixed(2)
      prev=a
    }
    if(series.length===1&&!c.depth&&!c.xy&&!c.gap&&!s.points.some(p=>p[2]===true)){
      html+='<defs><linearGradient id="tone'+id+'" x1="0" x2="0" y1="0" y2="1"><stop stop-color="'+s.color+'" stop-opacity=".21"/><stop offset="1" stop-color="'+s.color+'" stop-opacity=".015"/></linearGradient></defs><path d="'+path+' L'+X(s.points.at(-1)[0])+' '+(H-B)+' L'+X(s.points[0][0])+' '+(H-B)+'Z" fill="url(#tone'+id+')"/>'
    }
    html+='<path d="'+path+'" stroke="'+s.color+'" fill="none" stroke-width="'+(big?2:1.55)+'"/>'
    if((c.par||c.oxygen)&&s===series[0])s.points.forEach(([x,y,start],i,a)=>{
      if((!i||start)&&(i===a.length-1||a[i+1][2]))html+='<circle cx="'+X(x)+'" cy="'+Y(y)+'" r="2" fill="'+s.color+'"/>'
    })
    if(wave&&s===series[0]){
      html+='<path class="phase" d="'+path+'" stroke="#f3ffff" stroke-dasharray="6 3" stroke-width="1.7" vector-effect="non-scaling-stroke" fill="none"/>'
      keys+='<span style="--c:#fff">一阶瞬时位移</span>'
    }
    if(c.scatter&&s.points.length<=600||s.points.length<4)for(const [x,y] of s.points)html+='<circle cx="'+X(x)+'" cy="'+Y(y)+'" r="'+(s.points.length<5?3:1.45)+'" fill="'+s.color+'"/>'
    if((series.length>1||wave)&&!c.noKey)keys+='<span style="--c:'+s.color+'">'+esc(s.name)+'</span>'
  }
  if(c.logScale&&ymin<=0&&ymax>=0)
    html+='<path stroke="#ffd078" opacity=".65" stroke-dasharray="2 4" d="M'+L+' '+Y(1)+'H'+(W-R)+'"/>'
  if(c.par)for(const [z,label,color] of c.marks){
    html+='<path class="lightMark" stroke="'+color+'" stroke-dasharray="4 3" d="M'+X(z)+' '+T+'V'+(H-B)+'"/>'
    keys+='<span style="--c:'+color+'">'+esc(label)+'</span>'
  }
  // Keep the two ends distinct even when both peaks use the same pair.
  if(big&&c.oxygen)c.peaks.forEach(({peak:p,label,color},i)=>{
    if(!p)return
    const x=X(p.mid_m),y=i?H-B:T,dir=i?-1:1
    const other=c.peaks[1-i].peak
    const end=other&&Math.abs(x-X(other.mid_m))<2?(T+H-B)/2:i?T:H-B
    html+='<g class="oxygenPeak" fill="'+color+'"><path d="M'+(x-5)+' '+y+'h10l-5 '+(dir*8)+'z"/>'+
      '<line x1="'+x+'" x2="'+x+'" y1="'+y+'" y2="'+end+'" stroke="'+color+'" stroke-dasharray="4 3"/></g>'
    keys+='<span style="--c:'+color+'">'+label+' '+fmt(p.mid_m,1)+' m</span>'
  })
  if(big&&c.oxygen){
    const pigment=c.pigmentDepth!=null
    const [x,y]=series[0].points.find(p=>p[0]===(pigment?c.pigmentDepth:c.minimumDepth))
    html+='<circle class="oxygenMinimum" cx="'+X(x)+'" cy="'+Y(y)+'" r="4.5" fill="#0b1928" stroke="#ffe795" stroke-width="2"/>'
    keys+='<span style="--c:#ffe795">'+(pigment?'叶绿素峰值':'最低氧深度')+' '+fmt(x,1)+' m</span>'
  }
  html+='<g class="cursor" visibility="hidden"><line stroke="#ceeaff" opacity=".51" stroke-dasharray="3 3"/><circle r="3.7" stroke="#061923" stroke-width="1.3" fill="#fff"/></g>'
  plots.push({id,c,series,big,X,Y,W,H,L,T,R,B,xmin,xmax,ymin,ymax})
  return '<div class="plot" id="plot'+id+'">'+(keys?'<div class="key">'+keys+'</div>':'')+'<svg viewBox="0 0 '+W+' '+H+'" preserveAspectRatio="none" role="img" aria-label="'+esc(c.title)+'">'+html+'</svg><div class="tip"></div></div>'
}
function attachPlots(){
  for(const q of plots){
    const host=el('plot'+q.id),svg=host.querySelector('svg'),g=svg.querySelector('.cursor'),line=g.children[0],dot=g.children[1],tip=host.querySelector('.tip')
    const {W,H,L,T,R,B,c,X,Y,series}=q
    q.hide=()=>g.setAttribute('visibility','hidden')
    if(c.depth&&(c.observed||c.fieldKey)){
      q.atDepth=new Map()
      for(const s of series)for(const p of s.points)if(!q.atDepth.has(p[1]))q.atDepth.set(p[1],p)
    }
    if(c.stationDepths)q.atDepth=new Map(series[0].points.map((p,i)=>[c.stationDepths[i],p]))
    q.phase=svg.querySelector('.phase')
    let lastX,lastY
    q.move=([x,y])=>{
      if(x===lastX&&y===lastY&&g.getAttribute('visibility')==='visible')return
      lastX=x;lastY=y
      const px=X(x),py=Y(y)
      g.setAttribute('visibility','visible')
      const a=c.depth?[L,py,W-R,py]:[px,T,px,H-B]
      ;['x1','y1','x2','y2'].forEach((key,i)=>line.setAttribute(key,a[i]))
      dot.setAttribute('cx',px);dot.setAttribute('cy',py)
    }
    svg.onpointermove=e=>{
      const transform=svg.getScreenCTM()
      if(!transform)return
      const {x,y}=new DOMPoint(e.clientX,e.clientY).matrixTransform(transform.inverse())
      const h=host.getBoundingClientRect(),dx=e.clientX-h.left
      let best=Infinity,hit
      for(const s of c.oxygen?[series[0]]:c.cycles?series.slice(0,2):series)for(const p of s.points){
        const d=(X(p[0])-x)**2+(Y(p[1])-y)**2
        if(d<best){best=d;hit=[s,p]}
      }
      if(!hit)return
      const [s,p]=hit;q.hover=true;q.move(p)
      tip.innerHTML='<strong style="color:'+s.color+'">'+esc(s.name)+'</strong><br>'+esc(xLabel(p[0],c))+' · '+esc(fmt(p[1],4)+unit(c.yUnit))
      if(c.bathymetry||s.localBed){
        const {lat,lon}=(s.localBed?surfaceData.localSection:c).coordinates[s.points.indexOf(p)]
        tip.append(document.createElement('br'),fmt(Math.abs(lat),4)+'° '+(lat<0?'S':'N')+' · '+fmt(Math.abs(lon),4)+'° '+(lon<0?'W':'E'))
      }
      Locale.fitTip(tip)
      tip.style.display='block';tip.style.top=Math.max(0,e.clientY-h.top-tip.offsetHeight-8)+'px'
      tip.style.left=clamp(dx+10,0,h.width-tip.offsetWidth)+'px'
      if(c.trace){
        const ray=sample.rays[series.indexOf(s)],time=ray?.times[s.points.indexOf(p)]
        if(Number.isFinite(time))scene.cursorTime=clamp(time/scene.duration,0,1)
      }
      if(q.atDepth){
        q.depth=c.stationDepths?c.stationDepths[s.points.indexOf(p)]:p[1]
        if(c.stationDepths)tip.append(' · '+fmt(q.depth,1)+' m')
        alignDepth(q.depth)
      }
      if(c.cycles){
        q.cycleIndex=s.points.indexOf(p)
        q.cycleSeries=series.indexOf(s)
      }
      if(q.big||c.par||c.oxygen||c.cycles||q.atDepth||c.trace||c.geoTrack||c.geoSpeed){
        q.point=p
        syncTimeline()
        if(motion||c.par||c.oxygen||c.cycles)redraw()
      }
      if(c.bearing!==undefined){
        const {eastKm,northKm}=GeoFrame.along(c.bearing,p[0])
        highlightBed=s.localBed?-p[1]:-1
        bedCursor.set([.5+eastKm/52,.5-northKm/44.8,2]);redraw()
      }else if(c.bathymetry){
        highlightBed=p[1];bedCursor.set(c.axis==='EW'?[.5+p[0]/52,.5,0]:[.5,.5-p[0]/44.8,1]);redraw()
      }
      else if(c.depth||c.stationDepths){
        scene.focus=c.depth?p[1]:c.stationDepths[s.points.indexOf(p)]
        redraw()
      }
    }
    svg.onpointerleave=()=>{
      q.point=null;q.hover=false;tip.style.display='none';g.setAttribute('visibility','hidden')
      if(c.trace)scene.cursorTime=null
      if(q.atDepth){q.depth=null;alignDepth(null)}
      if(c.bathymetry||c.bearing!==undefined){highlightBed=-1;bedCursor.set([-1,-1]);redraw()}
      else if(c.depth||c.stationDepths){scene.focus=['ts','stability','compare'].includes(topic)?depthCursor:-1;redraw()}
      syncTimeline()
      if(motion)redraw()
    }
  }
}
function yearLabel(v){
  if(topic!=='enso')return Math.round(v)
  const m=Math.round(v*12)
  return Math.floor(m/12)+'-'+String(1+m%12).padStart(2,'0')
}
function xLabel(v,c){return c.xFmt?String(c.xFmt(v)):c.xUnit==='年'?String(yearLabel(v))+(topic==='enso'?'':' 年'):fmt(v,3)+unit(c.xUnit)}
