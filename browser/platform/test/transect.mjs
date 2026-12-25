// Exercise the packaged worker with pinned local files after the platform build.
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {inputs} from '../inputs.mjs'
import {packWorker} from '../pack-worker.mjs'

const read=path=>readFileSync(new URL('../'+path,import.meta.url),'utf8')
const {dispatch,uncached}=new Function('self',packWorker(await inputs())+`
return {dispatch,async uncached(files,args){
  const {data,grid,boundaries}=await readProfiles(files,atlas),rows=[]
  const err=engine.runTransect(data,grid,boundaries,args.depths,args.ray,String(args.bearing),args.levels,s=>rows.push(JSON.parse(s)))
  if(err)throw Error(err)
  return rows
}}`)({})
const combined=new Function('externalFormats','heading',
  ['charts','data-ui','combined'].map(name=>read('src/'+name+'.js')).join('\n;\n')+
  '\nreturn combinedStudy')([],(_,title)=>title)
const manifest=['profiles','transects'].flatMap(name=>JSON.parse(read('data/'+name+'.json')))
const batch=await dispatch({action:'init'})
const original=(await dispatch({action:'demoInput'})).files.slice()
const args={action:'transect',preset:true,depths:'10,50,100,200,300,700',bearing:42,ray:'10,1000,2',levels:true}
const names=(...ids)=>ids.map(id=>'D'+id+'_001.nc')
const atlantic=names(6902746,6902757,6902771)
const close=(x,y,tol=1e-8)=>assert.ok(Number.isFinite(x)&&Number.isFinite(y)&&Math.abs(x-y)<tol,x+' vs '+y)

async function line(order,options={}){
  const request={...args,order,...options}
  const {rows,origins}=await dispatch(request)
  const by=kind=>rows.filter(r=>r.kind===kind)
  const sites=by('section_station'),legs=by('transport_leg'),gradients=by('section_gradient')
  const [total]=by('transport_summary'),[front]=by('front_summary')
  const files=request.preset?order:order.map(i=>batch.names[i-1])
  assert.deepEqual(origins,files.map(name=>manifest.find(m=>m.path.endsWith('/'+name))))
  assert.deepEqual(sites.map(s=>s.wmo),files.map(name=>name.slice(1,8)))
  assert.deepEqual(sites.map(s=>s.station),files.map((_,i)=>i))
  assert.equal(legs.length,sites.length-1)
  assert.equal(total.reference_dbar,700)
  assert.deepEqual(total.bounds_dbar,[10,50,100,300,700])
  assert.equal(front.field,'ct')
  assert.equal(front.threshold_per_km,0.005)
  assert.equal(gradients.length,legs.length*sites[0].levels.length)
  for(const g of gradients){
    const a=sites[g.from_station],b=sites[g.to_station]
    assert.equal(g.to_station,g.from_station+1)
    const ct=s=>s.levels.find(l=>l.depth_m===g.depth_m).ct_c
    if(b.link==='local'&&Number.isFinite(ct(a))&&Number.isFinite(ct(b))){
      const expected=(ct(b)-ct(a))/b.leg_km
      close(g.ct_c_per_km,expected,1e-12)
      assert.equal(g.candidate,Math.abs(expected)>=front.threshold_per_km)
    }else{
      assert.equal(g.ct_c_per_km,null)
      assert.equal(g.candidate,null)
    }
  }
  const {stations}=combined({download:{}},{rows}).download.combined
  assert.deepEqual(stations.map(s=>s.wmo),sites.map(s=>s.wmo))
  return {rows,sites,legs,total,front,gradients,stations}
}

// The reference values use GSW-C at the observed pressures and an independent
// trapezoidal integration. They describe relative flow, not measured currents.
const a=await line(atlantic)
assert.equal(a.total.status,'complete')
close(a.total.left_relative_sv,5.599376401823266)
close(a.legs[0].left_relative_sv,4.568670914951945)
close(a.legs[1].left_relative_sv,1.0307054868713204)
close(a.sites[2].distance_km,211.78710197192652+222.1752608069325)
close(a.sites[2].time_offset_h,-11/60)
assert.deepEqual([a.front.eligible,a.front.candidates,a.front.unavailable],[12,4,0])
assert.equal(a.front.strongest.depth_m,50)
close(a.front.strongest.ct_c_per_km,-0.01216345396492022,1e-12)
for(const s of a.stations){
  assert.equal(s.heat_split,'ok')
  assert.equal(s.bias_split,'ok')
  close(s.mixed_heat_j_m2+s.below_heat_j_m2,s.heat_j_m2,1e-3)
  close(s.mixed_bias_m+s.below_bias_m,s.bias_m)
  close(s.thermal_n2+s.haline_n2,s.peak_n2,1e-14)
}
const reverse=await line(atlantic.toReversed(),{levels:false})
close(reverse.total.left_relative_sv,-a.total.left_relative_sv)
close(reverse.front.strongest.ct_c_per_km,-a.front.strongest.ct_c_per_km,1e-12)
for(const [i,leg] of a.legs.toReversed().entries()){
  const back=reverse.legs[i]
  close(back.left_relative_sv,-leg.left_relative_sv)
  for(const [j,l] of leg.layers.entries())close(back.layers[j].left_relative_sv,-l.left_relative_sv)
}
assert.deepEqual(reverse.stations.map(s=>s.bias_m),a.stations.map(s=>s.bias_m).reverse())

const polar=await line(names(6904086,6904087))
close(polar.total.left_relative_sv,0.13468452272295076)
close(polar.legs[0].layers[0].top_left_relative_m_s,0.0045256688)
const south=await line(names(5904676,5904679))
assert.equal(south.total.left_relative_sv,null)
assert.equal(south.legs[0].status,'coverage')
assert.equal(south.legs[0].left_relative_sv,null)
assert.deepEqual(south.legs[0].layers.slice(0,3).map(l=>l.left_relative_sv),[null,null,null])
close(south.legs[0].layers[3].left_relative_sv,0.9485100135602987)
assert.equal(south.sites[1].levels.find(l=>l.depth_m===200).method,'gap')
assert.equal(south.front.unavailable,1)
assert.equal(south.stations[1].heat_j_m2,null)

// The file order includes a profile without usable levels. Never silently
// substitute the list of visible stations, which would connect its neighbours.
const order=[2,3,10]
const custom=await line(order,{preset:false})
assert.equal(custom.total.left_relative_sv,null)
assert.equal(custom.stations[1].heat_split,'no_data')
assert.ok(custom.sites[1].levels.every(l=>l.method==='no_data'))
assert.equal(custom.front.unavailable,12)
assert.equal(custom.front.eligible,0)
const old=await dispatch({...args,action:'study',stagedFiles:order.map(i=>original[i-1])})
assert.deepEqual(custom.rows,await uncached(order.map(i=>original[i-1]),args))
assert.deepEqual(custom.rows.slice(0,old.length),old)
assert.equal(custom.rows[old.length].kind,'transport_summary')

for(const order of [[],[1],[1,1],[0,1],[1,2.5],[1,batch.names.length+1],Array.from({length:33},(_,i)=>i+1)]){
  await assert.rejects(dispatch({...args,preset:false,order}))
}
for(const overrides of [{order:[atlantic[0],'missing.nc']},{depths:'50,10'},{depths:'10,10'},{ray:'10,0,2'}]){
  await assert.rejects(dispatch({...args,order:atlantic,...overrides}))
}
for(const [index,file] of original.entries())assert.equal(await dispatch({action:'fileAt',index}),file)

// A preset must not replace or attribute public provenance to a user's batch.
const files=[original[9],original[1]]
await dispatch({action:'files',files})
await line(atlantic)
const local=await dispatch({...args,preset:false,order:[1,2]})
assert.deepEqual(local.origins,[])
assert.deepEqual(local.rows.filter(s=>s.kind==='section_station').map(s=>s.wmo),['6902757','6902746'])
for(const [index,file] of files.entries())assert.equal(await dispatch({action:'fileAt',index}),file)
console.log('Transect presets, relative transport, gradients, study diagnostics and file isolation verified.')
