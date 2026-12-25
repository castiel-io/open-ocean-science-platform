// Run after the platform build. Use the packaged worker and both real
// terrain products, including the geographic checks used by the renderer.
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {gunzipSync} from 'node:zlib'
import {inputs} from '../inputs.mjs'
import {packWorker} from '../pack-worker.mjs'

const read=name=>readFileSync(new URL('../'+name,import.meta.url),'utf8')
const dispatch=new Function('self',packWorker(await inputs())+'\nreturn dispatch')({})
const relief=new Function('globalThis',read('modules/relief/bundle.js')+'\nreturn globalThis.StationRelief')({})
const terrain=gunzipSync(readFileSync(new URL('../data/earth.gz',import.meta.url)))
const tracks=JSON.parse(read('data/track-bed.json'))
const {Transect,PathWater}=new Function('pathRelief','StationRelief','grid','externalFormats','clamp',
  ['geo-frame','science-scene','data-ui','transect','path-water'].map(k=>read('src/'+k+'.js')).join('\n;\n')+
  '\ngeo=grid;return {Transect,PathWater}')(tracks,relief,terrain,[],(x,a,b)=>Math.min(b,Math.max(a,x)))
const close=(a,b,eps)=>assert.ok(Number.isFinite(a)&&Math.abs(a-b)<=eps,a+' vs '+b)
const names=(...ids)=>ids.map(id=>'D'+id+'_001.nc')
const args={action:'transect',depths:'10,50,100,200,300,700',bearing:42,ray:'10,1000,2',levels:false}
async function line(order,preset=true){
  const job=await dispatch({...args,order,preset})
  return {...Transect.model(job),origins:job.origins}
}
const setup=(r,slope=false)=>PathWater.setup(r,r.origins,slope)
function run(env,source,angle,range=env.km*1000){
  const input={casts:env.columns,bed:env.bed,source,angle,range,slope:env.slope}
  return dispatch({action:'propagate',input})
}

// Reference endpoints from independent Cartesian integration with physical
// arclength as the independent variable. Tolerances describe agreement
// between numerical methods, not the uncertainty of the environmental data.
function check(path,z,t,length,slope=false){
  assert.equal(path.stop,'range')
  assert.deepEqual(path.audit.map(r=>r.step_m),slope?[40,20,10]:[200,100,50])
  for(const a of path.audit){
    assert.equal(a.stop,'range')
    close(a.z_m,z,2e-4)
    close(a.time_s,t,2e-8)
    close(a.length_m,length,2e-5)
  }
  close(path.points.at(-1)[1],z,5e-5)
  close(path.times.at(-1),t,1e-8)
  close(path.length,length,1e-5)
  assert.ok(path.fine_delta.depth_m<2e-4&&path.fine_delta.time_ms<2e-5)
  assert.equal(path.speeds.length,path.points.length)
  assert.equal(path.times.length,path.points.length)
}
await dispatch({action:'init'})
const ids=names(6902746,6902757,6902771)
const atlantic=await line(ids),a=setup(atlantic)
assert.deepEqual(a.models.map(m=>m.coarse),[false,false])
assert.equal(a.bed.length,966)
assert.equal(a.bed.filter(([x])=>x===a.columns[1].x).length,1)
assert.deepEqual(a.columns.map(c=>c.rows.length),[109,110,109])
const ocean=await run(a,1000,3)
check(ocean.variable,1609.10480011,290.76500411402,434156.65003044)
check(ocean.reference,1301.42341218,290.83227020166,434115.12794993)
close(ocean.comparison.time_delta_s,-.06726608764,1e-8)
close(ocean.comparison.depth_delta_m,307.68138793,5e-5)
close(ocean.comparison.constant_1500_bias_m,1500*290.76500411402-a.km*1000,1e-5)
close(ocean.comparison.reference_speed_bias_m,a.km*1000*(290.76500411402/290.83227020166-1),1e-5)
const reverse=setup(await line(ids.toReversed()))
assert.deepEqual(reverse.bed.map(p=>p[1]),a.bed.map(p=>p[1]).reverse())
for(const [i,[x]] of reverse.bed.entries())close(x+a.bed.at(-i-1)[0],a.km*1000,1e-5)
assert.equal(reverse.sites[0].wmo,'6902771')

// File numbers resolve against the actual batch, including when it is
// replaced with local files. No public origins belong to a user's files.
const pair=setup(await line([2,10],false))
check((await run(pair,1000,3)).variable,971.40408793,141.93223744673,211874.08150334)
const demo=await dispatch({action:'demoInput'})
await dispatch({action:'files',files:[demo.files[9],demo.files[1]]})
const custom=setup(await line([2,1],false))
assert.deepEqual(custom.origins,[])
assert.deepEqual(custom.columns,pair.columns)
assert.deepEqual(custom.bed,pair.bed)

const arctic=await line(names(6904086,6904087))
const north=await run(setup(arctic),200,0)
check(north.variable,216.19469915,50.94358554745,74788.67919178)
check(north.reference,216.65841079,50.94712322360,74789.27791448)
const south=setup(await line(names(5904676,5904679)))
const channel=await run(south,300,0)
check(channel.variable,370.80607731,122.12137644709,179299.03124857)
check(channel.reference,319.43282154,121.91337522834,179337.09623599)
const gap=await run(south,1000,3)
assert.equal(gap.variable.stop,'gap')
close(gap.variable.points.at(-1)[0],1886.84380769,1e-5)
close(gap.variable.points.at(-1)[1],1084.18373938,1e-5)
assert.equal(gap.reference.stop,'range')
assert.equal(gap.variable.fine_delta,null)
assert.ok(Object.values(gap.comparison).every(v=>v===null))

// Single water column held fixed. Only the bottom changes between runs.
const slope=setup(arctic,true)
assert.equal(slope.origins.length,1)
assert.equal(slope.bed.length,161)
const hit=await run(slope,100,5,8000)
check(hit.variable,12.79998265,5.53953474397,8130.66304735,true)
check(hit.reference,1061.22513223,5.49684622103,8057.89700170,true)
assert.deepEqual(hit.variable.events.map(e=>e.kind),['bottom'])
assert.deepEqual(hit.reference.events,[])
close(hit.variable.events[0].x,5519.70417526,1e-5)
close(hit.variable.events[0].z,712.763415,1e-5)
const limit=await run(slope,100,5)
assert.equal(limit.variable.stop,'coverage')
close(limit.variable.points.at(-1)[0],8026.74324631,1e-5)
assert.equal(limit.comparison.time_delta_s,null)

// Reusing the same float IDs at displaced positions cannot authorize the
// pinned route or the local grid. Shift all longitudes so lengths stay valid.
const shifted={...arctic,sites:arctic.sites.map(s=>({...s,lon:s.lon+.05}))}
assert.throws(()=>setup(shifted,true))
const fallback=setup(shifted)
assert.equal(fallback.models[0].coarse,true)
assert.match(fallback.models[0].source,/ETOPO1/)
assert.ok(fallback.bed.every(([,z])=>Number.isFinite(z)&&z>=0))
assert.notDeepEqual(fallback.bed,setup(arctic).bed)
for(const patch of [{time_qc:2},{position_qc:2},{link:'distance'},{wmo:arctic.sites[0].wmo}])
  assert.throws(()=>setup({...arctic,sites:[arctic.sites[0],{...arctic.sites[1],...patch}]}))
assert.throws(()=>setup({...arctic,total:{...arctic.total,time_span_h:24.01}}))
assert.throws(()=>setup({...arctic,coverage:[[]]}))
assert.throws(()=>setup({...arctic,km:1001}))
console.log('Observed sound paths, route provenance, terrain reflection and paired controls verified.')
