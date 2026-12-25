// The transient overlay uses the WebGL camera's projection. No scene texture
// readbacks, simulation steps or full-dataset scans during an animation frame.
const overlay=el('motion'),brush=overlay.getContext('2d')
let motion=null
globalThis.getOceanSection=()=>stations.filter(s=>(s.profile||0)===0)
function clearMotion(){
  motion=null;overlay.hidden=true
}
function prepareMotion(){
  clearMotion()
  document.body.classList.toggle('ideal-channel',topic==='coverage'||advancedSound()&&!!analysis?.soundRows)
  document.body.classList.toggle('catalog-focus',topic==='catalog'&&!!catalogTrack)
  document.body.classList.toggle('mapped',!!result.grid)
  if(result.regional){
    motion={regional:Regional.geometry(result.regional),route:[]}
    el('caption').textContent='剖面为背景站 6902746 · 区域值见逐年图'
  }else if(result.transect||result.propagation){
    motion={route:Transect.geometry(result.transect||result.propagation)}
    el('caption').textContent='所选站水柱 · 横向为示意'
  }else if(topic==='catalog'&&catalogTrack?.fixes.length){
    const fixes=catalogTrack.fixes
    motion={fixes:fixes.map(f=>[...GeoFrame.normal(f.entry,siteLon,siteLat),!!f.leg])}
  }else if(result.ensemble||result.tracks?.length>1){
    const track=result.charts[0].series[0].points
    let x0=Infinity,x1=-Infinity,y0=Infinity,y1=-Infinity
    for(const [x,y] of track){x0=Math.min(x0,x);x1=Math.max(x1,x);y0=Math.min(y0,y);y1=Math.max(y1,y)}
    const fit=Math.max((x1-x0)/2.12,(y1-y0)/1.58,.00001)
    const position=([x,y])=>[(x-(x0+x1)/2)/fit,-.095,-(y-(y0+y1)/2)/fit]
    const e=result.ensemble
    motion={paths:result.tracks?.slice(1,128).map(tr=>tr.map(position)),endpoints:e?.endpoints.map(position),center:e&&position(e.center),rings:e&&[e.r50/fit,e.r90/fit]}
    if(e)el('caption').textContent='橙色为集合终点 · 两圈分别为 50% 和 90% 包含半径'
  }else if(result.grid?.cells){
    const grid=result.grid
    const valid=grid.cells.filter(c=>c.status==='ok')
    if(valid.length){
      const vs=valid.map(c=>c.value)
      motion={grid,min:Math.min(...vs),max:Math.max(...vs),domain:result.download.domain}
      el('caption').textContent='站间定深分析 · 单独显示格点区域，北向朝上'
    }
  }else if(topic==='study'&&jobOutput?.rows?.length){
    const secs=jobOutput.rows.filter(s=>s.kind==='section_station')
    if(secs.length>1){
      const compared=jobOutput.comparison?.stations
      const sections=compared?compared.map(s=>({...s,levels:s.levels.map(l=>({...l.delta,depth_m:l.depth_m}))})):secs
      // Matched casts may have different gaps. Align cells by depth, never by row number.
      const depths=[...new Set(sections.flatMap(s=>s.levels.map(l=>l.depth_m)))].sort((a,b)=>a-b)
      const index=new Map(depths.map((z,i)=>[z,i]))
      if(depths.length&&result.charts[chartAt]?.fieldKey){
        motion={sections:sections.map(s=>{
          const levels=[]
          for(const l of s.levels)levels[index.get(l.depth_m)]=l
          return {...s,levels}
        }),depths,index}
      }
    }
  }else if(topic==='tsunami'&&result.charts[0].series[0].points.length>1){
    motion={arrival:result.charts[0].series[0].points}
  }
  if(motion)overlay.hidden=false
}
function projected(x,y,z){
  const px=matrix[0]*x+matrix[3]*y+matrix[6]*z+offset[0]
  const py=matrix[1]*x+matrix[4]*y+matrix[7]*z+offset[1]
  const w=1-(matrix[2]*x+matrix[5]*y+matrix[8]*z+offset[2])/6.8
  return [stageW*.5*(1+(px/w+shift[0])/extent[0]),stageH*.5*(1-(py/w+shift[1])/extent[1])]
}
window.addEventListener('tethyslanguage',()=>{
  if(motion)motion.tile=null
  drawMotion()
})
function drawMotion(){
  if(!motion||overlay.hidden||!stageW||!stageH)return
  const d=Math.min(2,devicePixelRatio)
  const w=Math.round(stageW*d),h=Math.round(stageH*d)
  if(overlay.width!==w||overlay.height!==h){overlay.width=w;overlay.height=h}
  const b=brush,x=scene.pulse
  b.setTransform(d,0,0,d,0,0);b.clearRect(0,0,stageW,stageH)
  b.lineCap='round';b.lineJoin='round';b.lineWidth=1.5
  const dot=(p,r,c)=>{b.fillStyle=c;b.beginPath();b.arc(p[0],p[1],r,0,Math.PI*2);b.fill()}
  const pin=(p,c)=>{dot(p,11,c+'33');dot(p,6,'#001829');dot(p,4,c);dot(p,1.7,'#fff')}
  const text=(s,p)=>{b.font='12px "Segoe UI",sans-serif';b.fillStyle='#e6f8ff';b.fillText(Locale.translate(s),p[0],p[1])}
  const {fixes,paths,endpoints,rings,center,grid,domain,min,max,sections,arrival}=motion
  if(motion.regional&&flight<.52)Regional.globe(motion.regional,b,pin,dot)
  else if(motion.route&&flight<.52)Transect.globe(motion.route,b,pin,dot,controlsOn==='science'?motion.along:null)
  if(fixes&&flight<.52){
    const j=motion.cursor??Math.round(x*(fixes.length-1))
    const point=i=>{
      const [u,v,t]=fixes[i]
      if((matrix[2]*u+matrix[5]*v+matrix[8]*t)*(6.8+radius)<radius)return null
      return projected(u*radius,(v-1)*radius,t*radius)
    }
    // Skip off-screen points without bridging gaps; the numeric output always
    // contains the complete track. Long tracks retain a moving local window.
    const start=Math.max(0,j-1300),end=Math.min(fixes.length-1,j+1300)
    b.beginPath();let prev=null
    for(let i=start;i<=end;i++){
      const p=point(i)
      if(prev&&p&&fixes[i][3]){b.moveTo(...prev);b.lineTo(...p)}
      prev=p
    }
    b.strokeStyle='#80e4ff91';b.stroke()
    b.beginPath();prev=null
    for(let i=Math.max(start,j-100);i<=j;i++){
      const p=point(i)
      if(prev&&p&&fixes[i][3]){b.moveTo(...prev);b.lineTo(...p)}
      prev=p
    }
    b.strokeStyle='#ffca62';b.lineWidth=2.7;b.stroke()
    if(prev)pin(prev,'#ffca62')
  }
  if(dig>.8&&paths)for(const tr of paths){
    if(!tr.length)continue
    const i=Math.round(x*(tr.length-1))
    b.strokeStyle='#61e3fc80';b.beginPath()
    for(let j=Math.max(0,i-18);j<=i;j++)b.lineTo(...projected(...tr[j]))
    b.stroke();dot(projected(...tr[i]),2.1,'#9bfaff')
  }
  if(dig>.8&&endpoints){
    for(const p of endpoints)dot(projected(...p),2.3,'#ffbb5ac2')
    for(const radius of rings){
      b.strokeStyle='#ffcf79';b.setLineDash([3,4]);b.beginPath()
      for(let j=0;j<=48;j++){
        const a=j*Math.PI/24
        b.lineTo(...projected(center[0]+radius*Math.sin(a),center[1],center[2]+radius*Math.cos(a)))
      }
      b.stroke();b.setLineDash([])
    }
  }
  if(grid||sections){
    const margin=stageW<540?12:32
    const width=Math.min(stageW-margin*2,grid?280:Math.max(300,sections.length*88),520),height=Math.min(stageH-110,210)
    if(height<72)return
    const l=stageW-width-margin,t=(stageH-height+55)/2
    const cols=grid?domain[4]:sections.length,rows=grid?domain[5]:motion.depths.length
    if(!rows)return
    const dx=width/cols,dy=(height-28)/rows
    const old=motion.tile
    if(!old||old.w!==w||old.h!==h||old.d!==d){
      const layer=document.createElement('canvas')
      layer.width=Math.ceil((width+24)*d);layer.height=Math.ceil((height+40)*d)
      const b=layer.getContext('2d')
      b.setTransform(d,0,0,d,(12-l)*d,(31-t)*d)
      const text=(s,p)=>{b.font='12px "Segoe UI",sans-serif';b.fillStyle='#e6f8ff';b.fillText(Locale.translate(s),p[0],p[1])}
      b.fillStyle='#031423ef';b.beginPath();b.roundRect(l-10,t-28,width+20,height+34,8);b.fill()
      b.strokeStyle='#51708980';b.lineWidth=1;b.stroke()
      const key=result.charts[chartAt]?.fieldKey||'ct_c'
      let lo=min,hi=max
      if(!grid){
        lo=Infinity;hi=-Infinity
        for(const s of sections)for(const v of s.levels)if(Number.isFinite(v?.[key])){lo=Math.min(lo,v[key]);hi=Math.max(hi,v[key])}
      }
      if(!Number.isFinite(lo))return
      for(let j=0;j<rows;j++)for(let i=0;i<cols;i++){
        const c=grid?.cells[(rows-1-j)*cols+i]
        const v=grid?(c.status==='ok'?c.value:null):sections[i].levels[j]?.[key]
        const f=(v-lo)/(hi-lo||1)
        b.fillStyle=Number.isFinite(v)?oceanRamp(f):'#142637'
        b.fillRect(l+i*dx,t+j*dy,Math.max(.6,dx-(grid?.cells?.length?0:1)),Math.max(.6,dy-(grid?.cells?.length?0:1)))
        if(!grid&&dy>=17&&dx>=51){
          b.textAlign='center';b.fillStyle=v!=null&&f>.38&&f<.86?'#061824':'#f3faff'
          b.font='12px Consolas,monospace'
          b.fillText(v==null?'—':fmt(v,2),l+(i+.5)*dx,t+(j+.5)*dy+4)
          b.textAlign='start'
        }
      }
      const title=grid?'格点估计 · '+labValues.hydro.mapDepth+' m':(result.charts[chartAt]?.title||'断面')+' · 按站序'
      b.font='12px "Segoe UI",sans-serif';b.fillStyle='#e6f8ff'
      b.fillText(Locale.translate(title),l,t-10,width-(sections?66:0))
      text(fmt(lo,3)+' – '+fmt(hi,3)+' '+(grid?grid.unit:result.charts[chartAt]?.xUnit||''),[l,t+height-8])
      motion.tile={w,h,d,layer}
    }
    const layer=motion.tile.layer
    b.drawImage(layer,l-12,t-31,layer.width/d,layer.height/d)
    if(grid){
      const q=plots.find(q=>q.big&&q.point)
      const f=q?clamp((q.point[0]-q.xmin)/(q.xmax-q.xmin),0,1):x
      b.fillStyle='#ffffffd4'
      b.fillRect(l+.5*dx+Math.round(f*(cols-1))*dx,t,1.4,height-28)
      for(const [i,p] of [station,stations[other]].entries()){
        const u=((p.lon-domain[0]+360)%360)/((domain[2]-domain[0]+360)%360)
        const v=(domain[3]-p.lat)/(domain[3]-domain[1])
        pin([l+.5*dx+u*(width-dx),t+.5*dy+v*(height-28-dy)],i?'#ffbe67':'#65fff5')
      }
    }else{
      const j=motion.cursor??Math.round(x*(rows-1))
      b.strokeStyle='#f8fdff';b.lineWidth=1.4;b.strokeRect(l,t+j*dy,width,dy)
      text(motion.depths[j]+' m',[l+width-64,t-10])
    }
  }
  if(arrival&&dig>.85){
    const a=arrival,h=arrivalPosition(x)*(a.length-1),j=Math.floor(h),p=a[j],next=a[j+1]||p,f=(p[0]+(next[0]-p[0])*(h-j))/(a.at(-1)[0]||1)
    const center=projected((f-.5)*2.24,.008,0)
    b.strokeStyle='#b9f9ff';b.beginPath();b.moveTo(...projected((f-.5)*2.24,.008,-1.1));b.lineTo(...projected((f-.5)*2.24,.008,1));b.stroke()
    pin(center,'#7cfff3')
  }
}
function oceanRamp(f){
  const stops=[[15,56,109],[23,107,154],[25,169,178],[121,220,200],[248,196,102],[235,102,61]]
  const u=clamp(f,0,1)*5,i=Math.min(4,Math.floor(u))
  return 'rgb('+stops[i].map((a,j)=>Math.round(a+(stops[i+1][j]-a)*(u-i))).join(',')+')'
}
function arrivalPosition(f){
  const a=motion.arrival,t=f*a.at(-1)[1]
  let l=0,r=a.length-1
  while(r-l>1){const m=(l+r)>>1;if(a[m][1]<t)l=m;else r=m}
  return (l+clamp((t-a[l][1])/(a[r][1]-a[l][1]||1),0,1))/(a.length-1)
}
