import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'

const source=readFileSync(new URL('../src/propagation.js',import.meta.url),'utf8')
const {trace,sample}=new Function(source+'\nreturn Propagation')()
const R=6371000,rad=Math.PI/180
const close=(a,b,tol)=>assert.ok(Number.isFinite(a)&&Math.abs(a-b)<=tol,a+' vs '+b+' ± '+tol)
const rows=(f,zs=Array.from({length:31},(_,i)=>i*100))=>zs.map((z,i)=>({z,c:f(z),level:i+1}))
const line=(range=10000,f=()=>1500,g=f)=>[{x:0,rows:rows(f)},{x:range,rows:rows(g)}]
const defaults={casts:line(),bed:[[0,3100],[10000,3100]],source:1000,angle:3,step:200,range:10000}
const run=(settings={},stop='range')=>{
  const cfg={...defaults,...settings},p=trace(cfg)
  assert.equal(p.stop,stop)
  assert.equal(p.points.length,p.times.length)
  assert.equal(p.points.length,p.speeds.length)
  if(stop==='range')assert.equal(p.points.at(-1)[0],cfg.range)
  for(let i=0;i<p.points.length;i++){
    const [x,z]=p.points[i]
    assert.ok(z>=0&&Number.isFinite(z)&&Number.isFinite(p.times[i]))
    if(i){
      assert.ok(x>p.points[i-1][0]&&x-p.points[i-1][0]<=cfg.step+1e-9)
      assert.ok(p.times[i]>p.times[i-1])
    }
    const c=sample(cfg.casts,x,z,cfg.uniform)
    assert.notEqual(c,null)
    close(p.speeds[i],c,1e-7)
  }
  return p
}

// Constant physical sound speed gives a straight chord in Cartesian space.
const chord=(z,a,x)=>({
  z:R-(R-z)*Math.cos(a)/Math.cos(a-x/R),
  length:(R-z)*Math.sin(x/R)/Math.cos(a-x/R)
})
for(const angle of [-3,0,3]){
  const p=run({angle}),end=chord(1000,angle*rad,10000)
  close(p.points.at(-1)[1],end.z,1e-7)
  close(p.length,end.length,1e-7)
  close(p.times.at(-1),end.length/1500,1e-10)
}

// In a radial linear gradient c=A+Bz, p=(R-z)cos(theta)/c is conserved.
// Integrate with respect to angle instead of range as an independent check.
{
  const A=1480,B=.023,K=A+B*R,from=5*rad,to=-3*rad
  const p=(R-1000)*Math.cos(from)/(A+B*1000)
  const sum=f=>{
    const n=16384,h=(from-to)/n
    let s=0
    for(let i=0;i<=n;i++)s+=(i===0||i===n?1:i%2?4:2)*f(Math.cos(to+i*h))
    return s*h/3
  }
  const range=sum(u=>R*u/(u+B*p)),time=sum(u=>p/(u*(u+B*p)))
  const length=sum(u=>K*p/(u+B*p)**2),depth=R-K*p/(Math.cos(to)+B*p)
  const r=run({angle:5,range,casts:line(range,z=>A+B*z)})
  close(r.points.at(-1)[1],depth,1e-6)
  close(r.length,length,1e-6)
  close(r.times.at(-1),time,1e-9)
}

// Linear horizontal gradient after spherical flattening. sin(theta)/C
// is constant and the time integral is log(tan(theta/2))/gradient.
{
  const C=1480,g=.004,x=10000,a=3*rad,p=Math.sin(a)/C
  const b=Math.asin(p*(C+x*g))
  const casts=line(x,z=>C*(1-z/R),z=>(C+x*g)*(1-z/R))
  const r=run({casts}),flat=run({casts,uniform:true})
  const depth=y=>R-(R-1000)*Math.exp(-y/R)
  close(r.points.at(-1)[1],depth((Math.cos(a)-Math.cos(b))/(g*p)),1e-7)
  close(r.times.at(-1),Math.log(Math.tan(b/2)/Math.tan(a/2))/g,1e-10)
  close(flat.points.at(-1)[1],depth(x*Math.tan(a)),1e-7)
  close(flat.times.at(-1),x/(C*Math.cos(a)),1e-10)
  assert.ok(flat.times.at(-1)>r.times.at(-1))
}

// Independent chord / slope intersection, local specular reflection and
// a second straight chord. The same bed applies to the uniform control.
for(const uniform of [true,false]){
  const a=8*rad,slope=-.01
  const p=run({source:20,angle:8,range:800,bed:[[0,100],[2000,80]],uniform})
  assert.deepEqual(p.events.map(e=>e.kind),['bottom'])
  let lo=0,hi=800
  for(let i=0;i<50;i++){
    const x=(lo+hi)/2
    if(chord(20,a,x).z<100+slope*x)lo=x
    else hi=x
  }
  const first=chord(20,a,hi)
  const out=2*Math.atan(slope/(1-first.z/R))-(a-hi/R)
  const last=chord(first.z,out,800-hi)
  close(p.events[0].x,hi,1e-7)
  close(p.events[0].z,first.z,1e-8)
  close(p.events[0].time,first.length/1500,1e-10)
  close(p.points.at(-1)[1],last.z,1e-7)
  close(p.length,first.length+last.length,1e-7)
}
{
  const p=run({source:20,angle:-8,range:500})
  assert.deepEqual(p.events.map(e=>e.kind),['surface'])
  assert.equal(p.events[0].z,0)
  // Narrow ridge and a turning ray touching a flat floor inside one step.
  const ridge=run({source:40,angle:0,range:100,bed:[[0,100],[49,100],[50,30],[51,100],[100,100]]},'turn')
  assert.equal(ridge.events.length,1)
  assert.ok(ridge.events[0].x>49&&ridge.events[0].x<50)
  const grazing=run({source:40,angle:75/R/rad,range:160,bed:[[0,40.0003],[160,40.0003]]})
  assert.equal(grazing.events.length,1)
  assert.ok(grazing.events[0].x<75)
}

// A depth break on either cast is a barrier even in a single coarse step.
// Original knots next to holes remain accessible; never invent a surface.
{
  const casts=line(),right=casts[1]
  right.rows=rows(z=>1500,[5,20,21,80,170])
  right.rows[2].gap=true
  assert.equal(sample(casts,0,1),1500)
  assert.equal(sample(casts,1,1),null)
  assert.equal(sample(casts,3000,20),1500)
  assert.equal(sample(casts,3000,20.5),null)
  assert.equal(sample(casts,3000,21),1500)
  assert.equal(sample(casts,3000,20.5,true),1500)
  assert.equal(sample(casts,11000,21),null)
  const p=run({casts,source:10,angle:30},'gap')
  assert.equal(p.points.at(-1)[1],20)
  const q=run({casts,source:15,angle:-10},'coverage')
  assert.equal(q.points.at(-1)[1],5)
  assert.equal(q.events.length,0)
  right.rows[2].gap=false
  right.rows[2].level++
  assert.equal(sample(casts,3000,20.5),null)
  right.rows=rows(z=>1500,[5,20,121])
  assert.equal(sample(casts,3000,60),null)
  casts.splice(1,0,{x:777,rows:rows(()=>1500)})
  assert.equal(run({casts,source:60,angle:0},'gap').points.at(-1)[0],777)
  run({casts,source:60,angle:0,uniform:true})
}
{
  const casts=line(10000,z=>1480+.02*Math.abs(z-1000))
  const p=run({casts,angle:0})
  close(p.points.at(-1)[1],1000,1e-10)
  close(p.times.at(-1),10000*(1-1000/R)/1480,1e-10)
  const q=run({bed:[[0,3000],[100,3000],[500,null],[10000,3000]]},'coverage')
  assert.equal(q.points.at(-1)[0],100)
  run({bed:[[0,0],[10000,0]]},'land')
  run({source:4000,bed:[[0,5000],[10000,5000]]},'coverage')
  const zeroSpeed=line(),duplicateDepth=line()
  zeroSpeed[0].rows[0].c=0
  duplicateDepth[0].rows.splice(1,0,{...duplicateDepth[0].rows[0]})
  for(const cfg of [{casts:zeroSpeed},{casts:duplicateDepth},{bed:[[0,975],[10000,975]]},
    {step:0},{angle:90},{range:10001},{source:-1},{bed:[[0,1],[10000,1]]},
    {casts:line(0)},{casts:[]},{bed:[]},{casts:[{x:0,rows:[{z:0,c:NaN}]},casts[1]]}])
    assert.equal(run(cfg,'invalid').points.length,0)
}
console.log('Propagation: spherical rays, gradients, boundaries, data limits and controls passed')
