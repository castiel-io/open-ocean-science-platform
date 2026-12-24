// Run after the platform build. Use its pinned local inputs, with no downloads.
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {inputs} from '../inputs.mjs'
import {packWorker} from '../pack-worker.mjs'

const read=path=>readFileSync(new URL('../'+path,import.meta.url),'utf8')
const worker=packWorker(await inputs())
const dispatch=new Function('self',worker+'\nreturn dispatch')({})
const engine=new Function('globalThis',read('modules/profiles/bundle.js')+'\nreturn globalThis.ProfileEngine')({})
const render=new Function('externalFormats','heading',
  ['charts','data-ui','combined'].map(name=>read('src/'+name+'.js')).join('\n;\n')+
  '\nreturn combinedStudy')([],(_,title)=>title)
const result=rows=>render({download:{},metrics:[],extra:''},{rows})
const summary=rows=>result(rows).download.combined
const close=(x,y,tolerance=1e-8)=>{
  assert.ok(Number.isFinite(x)&&Number.isFinite(y)&&Math.abs(x-y)<tolerance,x+' vs '+y)
}
const batch=await dispatch({action:'init'})
const args={action:'study',depths:'10,50,200,700',bearing:42,ray:'10,1000,2',levels:false}
const rows=await dispatch(args)
const out=result(rows),data=out.download.combined
assert.equal(data.stations.length,batch.names.length)
assert.equal(data,summary(rows))
assert.deepEqual(data.section_depths_m,[10,50,200,700])
assert.equal((out.extra.match(/<table>/g)||[]).length,3)
assert.doesNotMatch(out.extra,/undefined|NaN|Infinity|<button/)
assert.doesNotThrow(()=>JSON.stringify(data))
assert.deepEqual(data,summary(await dispatch({...args,levels:true})))

// The separate single-cast adapter runs the original MoonBit integrals over
// the clipped interval. It does not use the study projection or JS partition.
let heatChecks=0,biasChecks=0
for(const s of data.stations){
  const p=batch.profiles.find(p=>p.wmo===s.wmo&&p.direction===s.direction&&
    p.profile===0&&p.cycle===s.cycle)
  if(s.status!=='included'){
    assert.equal(s.heat_split,'no_data')
    assert.equal(s.bias_split,'no_data')
    assert.equal(s.peak_n2,null)
    assert.equal(s.section_valid,0)
    continue
  }
  if(s.heat_j_m2!=null&&s.mld_m!=null){
    assert.equal(s.heat_split,'ok')
    close(s.mixed_heat_j_m2+s.below_heat_j_m2,s.heat_j_m2,1e-3)
  }
  if(s.bias_m!=null&&s.mld_m!=null){
    assert.equal(s.bias_split,'ok')
    close(s.mixed_bias_m+s.below_bias_m,s.bias_m)
    close(s.two_way_s*750-990,s.bias_m)
  }
  if(s.peak_n2!=null){
    assert.ok(s.peak_top_m>=s.mld_m&&s.peak_bottom_m-s.peak_top_m<=100)
    close(s.thermal_n2+s.haline_n2,s.peak_n2,1e-14)
  }
  if(s.heat_split!=='ok'&&s.bias_split!=='ok')continue
  const {raw}=engine.analyze(p,{bottom:Math.min(s.mld_m,700),receiver:Math.min(s.mld_m,1000),range:1})
  close(raw.mld,s.mld_m)
  if(s.bias_split==='ok'){
    close(raw.bias,s.mixed_bias_m)
    biasChecks++
  }
  if(s.heat_split==='ok'){
    close(raw.heatGJ*1e9,s.mixed_heat_j_m2,1e-3)
    heatChecks++
  }
  if(s.peak_n2!=null)close(raw.n2,s.peak_n2,1e-12)
}
assert.ok(heatChecks>=2&&biasChecks>=2)
const pacific=s=>s.wmo==='5900400'&&s.cycle===1&&s.profile===0
const first=data.stations.find(pacific)
close(first.bias_m,4.48799532)
assert.ok(first.mixed_bias_m<0&&first.below_bias_m>0)

// Reversing a transect must not change which cast supplies each diagnostic.
const alt=await dispatch({...args,ray:'200,300,3'})
const reversed=summary(alt.toReversed())
assert.deepEqual(reversed.stations.map(s=>s.wmo),data.stations.map(s=>s.wmo).reverse())
const deep=reversed.stations.find(pacific)
assert.equal(deep.mixed_bias_m,0)
close(deep.bias_m,deep.below_bias_m)
assert.equal(deep.mixed_heat_j_m2,first.mixed_heat_j_m2)
const shallow=summary(await dispatch({...args,ray:'10,20,1'})).stations.find(pacific)
assert.equal(shallow.below_bias_m,0)
close(shallow.bias_m,shallow.mixed_bias_m)

function modified(kind,edit){
  const copy=structuredClone(rows.filter(pacific))
  edit(copy.find(r=>r.kind===kind))
  return summary(copy).stations[0]
}
const gap=modified('profile3d',p=>{p.levels.find(l=>l.depth_m>100).connected_to_previous=false})
assert.equal(gap.heat_split,'gap')
assert.equal(gap.mixed_bias_m,null)
const unknown=modified('profile',p=>{p.mld_m=null})
assert.equal(unknown.bias_split,'no_mld')
assert.equal(unknown.mixed_heat_j_m2,null)
assert.equal(unknown.peak_n2,null)
assert.equal(unknown.bias_m,first.bias_m)
const short=modified('profile3d',p=>{p.levels=p.levels.filter(l=>l.depth_m<900)})
assert.equal(short.bias_split,'outside')
assert.equal(short.heat_split,'ok')
const corrupt=modified('science',s=>{s.vertical.bias_at_1500_m+=1})
assert.equal(corrupt.bias_split,'mismatch')
assert.equal(corrupt.mixed_bias_m,null)
assert.equal(corrupt.heat_split,'ok')
const front=await dispatch({action:'hydro',options:{section:'10,50',front:'ct,0.005'}})
assert.equal(summary(front),undefined)
console.log('Combined study verified:',data.stations.length,'stations,',heatChecks,'heat and',biasChecks,'bias checks')
