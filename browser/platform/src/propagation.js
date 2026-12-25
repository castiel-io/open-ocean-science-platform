// Forward rays in the vertical plane of a survey line. Horizontal x is
// surface arc length, z depth (both metres), angle positive down from local
// horizontal. The input casts already contain sound speeds at observed levels.
const Propagation=(()=>{
  const R=6371000,finite=Number.isFinite
  const broken=(a,b)=>b.gap||b.z-a.z>100||a.level!=null&&b.level!==a.level+1
  function lower(rows,z,down){
    let i=0,j=rows.length
    while(i<j){
      const k=(i+j)>>1
      if(rows[k].z<z||down&&rows[k].z===z)i=k+1
      else j=k
    }
    return i
  }
  // A knot itself is a valid sample even beside a hole. To advance we
  // additionally require a valid interval on the outgoing side of that knot.
  function speed(rows,z){
    const i=lower(rows,z,false),a=rows[i-1],b=rows[i]
    if(b?.z===z)return b.c
    if(!a||!b||broken(a,b))return null
    return a.c+(b.c-a.c)*(z-a.z)/(b.z-a.z)
  }
  function sample(casts,x,z,uniform=false){
    if(!finite(x)||!finite(z)||x<0||x>casts.at(-1)?.x||!casts.length)return null
    if(uniform)return speed(casts[0].rows,z)
    let i=0
    while(casts[i].x<x)i++
    const b=casts[i],v=speed(b.rows,z)
    if(b.x===x||v==null)return v
    const a=casts[i-1],u=speed(a.rows,z)
    return u==null?null:u+(v-u)*(x-a.x)/(b.x-a.x)
  }
  // c(x+dx,z+dz) = c + cx*dx + cz*dz + cxz*dx*dz in this cell.
  // Intersect both original depth grids; never regrid across a missing level.
  function field(left,right,x,z,down){
    const a=left.rows,b=right.rows
    const i=lower(a,z,down),j=lower(b,z,down)
    if(!i||!j||!a[i]||!b[j])return {stop:'coverage'}
    const p=a[i-1],q=a[i],s=b[j-1],t=b[j]
    if(broken(p,q)||broken(s,t))return {stop:'gap'}
    const g=(q.c-p.c)/(q.z-p.z),k=(t.c-s.c)/(t.z-s.z)
    const u=p.c+g*(z-p.z),v=s.c+k*(z-s.z)
    const width=left===right?1:right.x-left.x,f=left===right?0:(x-left.x)/width
    return {top:Math.max(p.z,s.z),bottom:Math.min(q.z,t.z),
      c:u+f*(v-u),cx:(v-u)/width,cz:g+f*(k-g),cxz:(k-g)/width}
  }
  // Spherical eikonal equations with x as independent variable. A physical
  // horizontal increment is h dx. Equivalently flatten depth to -R log h
  // and speed to c/h. Arclength and one-way time use the physical metric.
  function derivative(cell,dx,z,dz,a){
    const h=1-z/R,tan=Math.tan(a),l=h/Math.cos(a)
    const c=cell.c+cell.cx*dx+(cell.cz+cell.cxz*dx)*dz
    return {v:h*tan,w:cell.axis?0:((cell.cx+cell.cxz*dz)*tan-h*(cell.cz+cell.cxz*dx))/c-1/R,t:l/c,l}
  }
  function advance(cell,z,a,k,d){
    const m=d/2
    const b=derivative(cell,m,z+m*k.v,m*k.v,a+m*k.w)
    const c=derivative(cell,m,z+m*b.v,m*b.v,a+m*b.w)
    const e=derivative(cell,d,z+d*c.v,d*c.v,a+d*c.w)
    return {d,z:z+d*(k.v+2*b.v+2*c.v+e.v)/6,a:a+d*(k.w+2*b.w+2*c.w+e.w)/6,
      time:d*(k.t+2*b.t+2*c.t+e.t)/6,length:d*(k.l+2*b.l+2*c.l+e.l)/6}
  }
  const velocity=p=>(1-p.z/R)*Math.tan(p.a)
  // Find the first contact with a linear boundary. Also check an interior
  // extremum when both ends of the trial step are on the water side.
  function contact(trial,at,z,v,edge,slope,sign,kind){
    const y0=sign*(z-edge),v0=sign*(v-slope)
    const clearance=p=>sign*(p.z-(edge+p.d*slope))
    const rate=p=>sign*(velocity(p)-slope)
    let p=trial
    if(v0<0&&rate(p)>0){
      let lo=0,hi=p.d
      for(let i=0;i<33;i++){
        p=at((lo+hi)/2)
        if(rate(p)>0)hi=p.d
        else lo=p.d
      }
    }
    if(clearance(p)>0||y0===0&&v0===0&&clearance(p)===0&&rate(p)===0)return trial
    // A tangency on the boundary cannot be advanced into the forbidden side.
    if(y0<=0&&v0<=0)return {d:0,kind:'turn'}
    let lo=0,hi=p.d
    for(let i=0;i<45;i++){
      const y=clearance(p)
      if(Math.abs(y)<1e-10||hi-lo<1e-10)break
      if(y<0)hi=p.d
      else lo=p.d
      const next=p.d-y/rate(p)
      p=at(next>lo&&next<hi?next:(lo+hi)/2)
    }
    return {...p,z:edge+p.d*slope,kind}
  }
  function trace({casts,bed,source,angle,range,step,uniform=false}){
    const points=[],times=[],speeds=[],events=[]
    let x=0,z=source,a=angle*Math.PI/180,time=0,length=0,i=1,j=1
    const finish=stop=>({points,times,speeds,events,stop,length})
    const append=c=>{points.push([x,z]);times.push(time);speeds.push(c)}
    const reflect=(kind,slope)=>{
      events.push({kind,x,z,time})
      a=2*Math.atan(slope/(1-z/R))-a
    }
    if(!Array.isArray(casts)||casts.length<2||casts[0]?.x!==0||
      casts.some((s,n)=>!finite(s?.x)||n&&s.x<=casts[n-1].x||!Array.isArray(s.rows)||
        s.rows.some((r,k)=>!finite(r?.z)||r.z<0||r.z>=R||!finite(r.c)||r.c<=0||k&&r.z<=s.rows[k-1].z))||
      !Array.isArray(bed)||bed.length<2||bed[0]?.[0]!==0||
      bed.some((p,n)=>!Array.isArray(p)||!finite(p[0])||n&&p[0]<=bed[n-1][0]||p[1]!=null&&!finite(p[1]))||
      ![source,angle,range,step].every(finite)||source<0||Math.abs(angle)>=90||step<=0||
      range<=0||range>casts.at(-1).x||range>bed.at(-1)[0])return finish('invalid')
    if(bed[0][1]==null)return finish('coverage')
    if(bed[0][1]<=0)return finish('land')
    if(source>bed[0][1])return finish('invalid')
    const initial=speed(casts[0].rows,z)
    if(initial==null)return finish(field(casts[0],casts[0],0,z,true).stop)
    append(initial)
    while(x<range){
      if(points.length>=150000||events.length>=1024)return finish('limit')
      if(Math.abs(a)>=Math.PI/2-1e-6)return finish('turn')
      while(x>=casts[i].x)i++
      while(x>=bed[j][0])j++
      const left=uniform?casts[0]:casts[i-1],right=uniform?casts[0]:casts[i]
      const [u,b]=bed[j-1],[v,d]=bed[j]
      if(b==null||d==null)return finish('coverage')
      const slope=(d-b)/(v-u),floor=b+slope*(x-u)
      if(floor<=0)return finish('land')
      if(z>floor+1e-7)return finish('invalid')
      if(z===0&&a<0)reflect('surface',0)
      if(z>=floor-1e-10&&(1-z/R)*Math.tan(a)>slope)reflect('bottom',slope)
      if(Math.abs(a)>=Math.PI/2-1e-6)return finish('turn')
      let cell=field(left,right,x,z,a>=0)
      if(a===0){
        const up=field(left,right,x,z,false)
        // A horizontal launch exactly at a cusp minimum follows the axis
        // if both one-sided gradients refract back towards it.
        const curve=f=>derivative(f,0,z,0,0).w
        if(!up.stop&&curve(up)<0)cell=up
        else if(!up.stop&&!cell.stop&&curve(cell)<0)cell.axis=true
        else if(!cell.stop&&curve(cell)<0)return finish(up.stop)
      }
      if(cell.stop)return finish(cell.stop)
      const k=derivative(cell,0,z,0,a)
      const end=Math.min(range,casts[i].x,v)
      const dx=Math.min(end-x,step,200,.02/Math.abs(k.w),100/Math.abs(k.v))
      const at=h=>advance(cell,z,a,k,h)
      let next=at(dx)
      // Keep only the part of the trial inside this bilinear cell and
      // terrain segment. Restart integration exactly at each contact.
      next=contact(next,at,z,k.v,cell.top,0,1,'top')
      if(next.d>0)next=contact(next,at,z,k.v,cell.bottom,0,-1,'lower')
      if(next.d>0)next=contact(next,at,z,k.v,floor,slope,-1,'bottom')
      if(!(x+next.d>x)||!(next.length>0)||!finite(next.time))return finish('turn')
      const dz=next.z-z
      x=next.d===end-x?end:x+next.d
      z=next.z;a=next.a;time+=next.time;length+=next.length
      append(cell.c+cell.cx*next.d+(cell.cz+cell.cxz*next.d)*dz)
      if(next.kind==='bottom')reflect('bottom',slope)
      else if(next.kind==='top'&&z===0)reflect('surface',0)
    }
    return finish('range')
  }
  return {trace,sample}
})()
