import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import vm from 'node:vm'
const context={}
vm.runInNewContext(readFileSync(new URL('./bundle.js',import.meta.url),'utf8'),context)
const {profiles,analyze,near,defaults}=context.ProfileEngine
const [pacific,atlantic]=profiles
function close(x,y,tolerance=1e-7){assert.ok(Math.abs(x-y)<tolerance,x+' vs '+y)}
function checkPaths(out,profile) {
  const speed=profile.rows.find(r=>r.z===out.source)?.c
  for(const path of [...out.rays,...out.arrivals]){
    const {points,times,time}=path
    assert.equal(points.length,times.length)
    assert.ok(points.length>=2)
    assert.equal(times[0],0)
    assert.equal(times.at(-1),time)
    assert.equal(points[0][0],0)
    assert.equal(points[0][1],out.source)
    for(let i=1;i<points.length;i++) {
      assert.ok(times[i]>times[i-1] && Number.isFinite(times[i]))
      assert.ok(points[i][0]>points[i-1][0] && points[i].every(Number.isFinite))
    }
  }
  for(const r of out.rays) {
    assert.ok(['range','edge','gap','critical','limit'].includes(r.stop))
    assert.equal(r.points.at(-1)[0],r.distance)
    assert.equal(r.points.at(-1)[1],r.depth)
    for(const e of r.events){
      const i=r.points.findIndex(([x])=>x===e.x)
      assert.ok(i>=0)
      assert.equal(r.times[i],e.time)
      assert.equal(r.points[i][1],e.z)
    }
  }
  for(const a of out.arrivals) {
    assert.ok(Math.abs(a.angle)<=out.aperture+1e-12)
    const {points,times,reflections,surfaceHits,bottomHits}=a
    assert.equal(reflections,points.length-2)
    assert.equal(reflections,Math.abs(a.image))
    assert.equal(points.at(-1)[0],out.range)
    assert.equal(points.at(-1)[1],out.receiver)
    const contacts=points.slice(1,-1)
    assert.equal(surfaceHits,contacts.filter(p=>p[1]===0).length)
    assert.equal(bottomHits,contacts.filter(p=>p[1]===out.water).length)
    assert.equal(surfaceHits+bottomHits,reflections)
    let total=0
    for(let i=1;i<points.length;i++){
      const [x0,z0]=points[i-1], [x,z]=points[i]
      total+=Math.hypot(x-x0,z-z0)
      close(times[i],total/speed,1e-10)
      const direction=Math.atan2(z-z0,x-x0)*180/Math.PI
      close(direction,a.angle*(i%2?1:-1),1e-9)
    }
    close(total,a.length,1e-8)
  }
}
assert.equal(near(-133,-32,100)[0].profile.id,pacific.id)
assert.equal(near(-60,20,100)[0].profile.id,atlantic.id)
assert.equal(near(0,0,1).length,0)
assert.equal(near(180,0,120,[{lon:-179,lat:0}]).length,1)
for(const [profile,n,mld,heatGJ,twoWay,bias] of [
 [pacific,55,124.85563752,29.90822310,1.3259839937599305,4.48799532],
 [atlantic,109,24.75158883,48.79703086,1.3100716470039542,-7.44626475]
]){
 const out=analyze(profile)
 checkPaths(out,profile)
 assert.equal(out.stability.length,n-1)
 assert.equal(out.raw.valid,n)
 close(out.raw.mld,mld)
 close(out.raw.heatGJ,heatGJ)
 close(out.raw.twoWay,twoWay,1e-12)
 close(out.raw.bias,bias)
 assert.equal(out.rays.length,5)
 assert.ok(out.rays.every(r=>r.points.at(-1)[0]===46790))
 assert.equal(out.arrivals.length,out.raw.arrivalCount)
 assert.ok(analyze(profile,{frequency:25}).raw.bestLoss>out.raw.bestLoss)
 assert.ok(analyze(profile,{bottom:300}).raw.heatGJ<heatGJ)
 assert.ok(analyze(profile,{receiver:200}).raw.twoWay<twoWay)
 for(const angle of [-10,-4,-.1,0,3.5,10]){
   const {rays,source}=analyze(profile,{angle,range:30000,source:450})
   assert.equal(rays.length, angle===0||angle===-.1?3:5)
   for(const r of rays){
     assert.equal(r.points[0][1],source)
     assert.ok(r.points.every(([x,z],i)=> x>=0 && x<=30000 && z>=out.minDepth && z<=out.maxDepth && (i===0 || x>r.points[i-1][0])))
     if(r.stop==='range')assert.equal(r.distance,30000)
   }
 }
}
const full=analyze(pacific)
assert.equal(full.aperture,10)
const narrow=analyze(pacific,{aperture:2})
assert.equal(narrow.arrivals.length,1)
assert.equal(narrow.arrivals[0].image,0)
assert.deepEqual(narrow.rays,full.rays)
const wide=analyze(pacific,{aperture:90})
assert.equal(wide.arrivals.length,13)
assert.equal(wide.raw.higherOrdersPossible,true)
checkPaths(wide,pacific)
assert.equal(analyze(pacific,{aperture:0}).arrivals.length,0)
assert.equal(analyze(pacific,{aperture:0,receiver:full.source}).arrivals.length,1)
assert.equal(analyze(pacific,{aperture:-1}).aperture,0)
assert.equal(analyze(pacific,{aperture:91}).aperture,90)
const shortBed=analyze(pacific,{source:450,receiver:800,range:100000,water:1300})
assert.equal(shortBed.arrivals.length,13)
assert.ok(shortBed.arrivals.some(a=>a.reflections===6))
checkPaths(shortBed,pacific)
checkPaths(analyze(pacific,{angle:5}),pacific)
checkPaths(analyze(pacific,{range:1}),pacific)
const exactTurn=full.rays.find(r=>r.angle===3).events[0]
checkPaths(analyze(pacific,{range:exactTurn.x}),pacific)
assert.equal(analyze(pacific,{receiver:9000}).arrivals.length,0)
assert.equal(analyze(pacific,{range:1}).arrivals.length,0)
assert.equal(analyze({rows:[]}).arrivals.length,0)
close(full.raw.n2,4.91304040257e-5,1e-13)
close(full.raw.upper,838.5120288857778)
close(full.raw.lower,1556.0541300295383)
close(full.raw.cycleM,46785.504148,1e-5)
close(full.raw.cycleS,31.529928747)
assert.equal(analyze(pacific,{angle:5}).raw.stop,'edge')
assert.ok(analyze(pacific,{angle:5}).raw.distance<46790)
const gap=analyze({rows:pacific.rows.filter(r=>r.level!==46&&r.level!==18),lat:pacific.lat})
assert.equal(gap.raw.twoWay,undefined)
assert.equal(gap.raw.heatGJ,undefined)
assert.equal(gap.stability.length,50)
assert.equal(gap.raw.stop,'gap')
const shallow={lat:80,rows:pacific.rows.slice(0,4)}
const short=analyze(shallow)
assert.equal(short.stability.length,3)
assert.equal(short.raw.heatGJ,undefined)
assert.equal(short.raw.valid,4)
assert.equal(near(0,0,-1).length,0)
for(const p of [{}, {rows:[]}, {rows:[null]}, {rows:[pacific.rows[0]]}]) {
  assert.equal(analyze(p).rays.length,0)
  assert.equal(analyze(p).stability.length,0)
  assert.ok(Number.isFinite(defaults(p).source))
}
console.log('ProfileEngine — profiles, diagnostics, N², refraction, event times, multipath contacts, gaps, clipping and nearest-station selection passed')
