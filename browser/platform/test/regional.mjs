// Run after the platform build. No network required.
import {inputs} from '../inputs.mjs'
import {packWorker} from '../pack-worker.mjs'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'

const read=path=>readFileSync(new URL('../'+path,import.meta.url),'utf8')
const stats=new Function(read('src/regional-stats.js')+'\nreturn RegionalStats')()
const data=JSON.parse(read('data/regional.json'))
const woa=JSON.parse(read('data/woa-january.json'))
const close=(x,y,tol=1e-10)=>assert.ok(Number.isFinite(x)&&Math.abs(x-y)<tol,x+' vs '+y)
const options={start:2005,end:2014,from:2015,to:2024,pressure:100,field:'anomaly'}

// Uneven vertical spacing, exact endpoints and a missing corner. Zero-weight
// neighbours do not participate, but any missing positive weight invalidates a match.
const grid={lon:[-2,2],lat:[0,2],z:[0,10,50],
  t:[[[0,null],[4,8]],[[10,14],[18,22]],[[30,34],[38,42]]]}
const at=(...point)=>stats.normal(grid,...point)
assert.equal(at(-2,0,0),0)
assert.equal(at(2,2,50),42)
assert.equal(at(-2,1,0),2)
assert.equal(at(2,1,10),18)
assert.equal(at(-1,1.5,20),22)
assert.equal(at(-1,1.5,9.999),null)
for(const point of [[-2.01,0,0],[2.01,2,50],[2,-.01,10],[2,2.01,10],[2,2,-.01],[2,2,50.01],
  [null,2,10],[2,NaN,10],[2,2,Infinity],[2,2,'10']])assert.equal(at(...point),null)
const levels=[null,{z:20,t90:23,t:25},{z:5,t90:22},{z:10,t90:null},{z:10,t90:Infinity}]
stats.prepare({casts:[{lon:-1,lat:1.5,levels}]},grid)
assert.deepEqual(levels.map(l=>l?.anomaly??null),[null,1,null,null,null])
assert.equal(levels[2].normal,null)

// Inclusive, ordered, disjoint periods. Gaps and single-year windows are valid.
for(const patch of [{start:2004},{start:2015},{end:2015},{end:2004},{from:2025},{to:2014},
  {to:2025},{end:2012.5},{to:NaN},{start:'2005'},{pressure:0},{pressure:'100'},{field:'normal'},
  {field:'__proto__'}])assert.throws(()=>stats.compare(data,{...options,...patch}),/invalid/)
assert.throws(()=>stats.annual(data,75,'t'),/invalid/)
assert.throws(()=>stats.annual(data,100,'unknown'),/invalid/)

// More casts in a cell or year must not give that cell or year extra weight.
// Keep valid casts from incomplete years visible but out of the period mean.
const sample={years:[2005,2009],pressures:[100],cells:data.cells,coverage:[],casts:[]}
function year(year,groups){
  for(const [cell,group] of groups.entries()){
    sample.coverage.push({year,cell,candidates:4,profiles:10})
    for(const t of group)sample.casts.push({date:year+'-01-15',cell,levels:[t===null?null:{t}]})
  }
}
year(2005,[[0,4],[2],[2],[2]])
year(2006,[[100],[100],[100],[null]])
year(2007,[[6],[6],[6],[6]])
year(2008,[[-1],[-1],[-1],[-1]])
year(2009,[[null],[NaN],[],[]])
const request={...options,end:2007,from:2008,to:2009,field:'t'}
const result=stats.compare(sample,request)
assert.deepEqual(result.years.map(y=>[y.count,y.covered]),[[5,4],[3,3],[4,4],[4,4],[0,0]])
assert.equal(result.years[1].cells[3].mean,null)
assert.equal(result.years[1].mean,null)
assert.equal(result.years[4].mean,null)
close(result.early.mean,4)
close(result.late.mean,-1)
close(result.delta,-5)
assert.deepEqual([result.early.used,result.early.missing,result.early.casts_used,result.early.casts_valid],[2,[2006],9,12])
assert.deepEqual([result.late.used,result.late.missing,result.late.casts_used,result.late.casts_valid],[1,[2009],4,4])
const gap=stats.compare(sample,{...request,start:2006,end:2006,to:2008},result.years)
assert.deepEqual([gap.early.mean,gap.early.used,gap.early.casts_used,gap.early.casts_valid,gap.delta],[null,0,0,3,null])
assert.equal(stats.compare(sample,{...request,from:2009}).delta,null)

// Independent Python reference from NOAA WOA23 January DAT (1991–2020),
// adjusted Argo in-situ temperature and actual depth in metres at each pressure.
assert.deepEqual([data.month,data.bounds,data.years,data.casts.length],[1,[-70,20,-50,30],[2005,2024],157])
assert.equal(woa.sha256,'a237981299b0a01b7445220fd3cf5e1d19d896caddc0affd962775d893c18be6')
assert.deepEqual([woa.lon.length,woa.lat.length,woa.z.length],[22,12,47])
assert.equal(woa.t.flat(2).filter(t=>t===null).length,94)
stats.prepare(data,woa)
const matched=data.casts.flatMap(c=>c.levels).filter(Boolean)
assert.equal(matched.length,909)
assert.ok(matched.every(l=>Number.isFinite(l.anomaly)&&Number.isFinite(l.normal)))
close(matched[0].normal,25.85674987698801)
close(matched[0].anomaly,-.6770827482590427)
close(matched.at(-1).normal,7.0459001000115205)
close(matched.at(-1).anomaly,.2575946572929606)
for(const [pressure,n1,n2,a,b] of [
  [10,70,77,-.1506753810612701,.4048438361296583],
  [50,73,79,-.12769236440201556,.43612445309124387],
  [100,77,79,-.28508832498691605,.49863932430137725],
  [200,78,77,-.11846996340753484,.29373606803121477],
  [500,76,77,-.030001373054728088,.11526329488300227],
  [1000,73,73,-.03867166744704033,.0732207016015318]
]){
  const {early,late,delta,years}=stats.compare(data,{...options,pressure})
  assert.deepEqual([early.used,late.used,early.casts_used,late.casts_used],[10,10,n1,n2])
  assert.ok(years.every(y=>y.covered===4&&y.cells.every(c=>c.n===1||c.n===2)))
  close(early.mean,a)
  close(late.mean,b)
  close(delta,b-a)
}
const years=stats.annual(data,100,'anomaly'),first=years[0]
assert.deepEqual(stats.compare(data,options,years),stats.compare(data,options))
assert.deepEqual([first.year,first.profile_count,first.count,first.cells[0].indices],[2005,65,8,[0,1]])
close(first.cells[0].mean,.07795154381031644)
close(first.mean,.05777587405468998)
const south=570975.5098095172,north=548189.9369540496
for(const [i,c] of first.cells.entries()){
  const area=i<2?south:north
  close(c.area_km2,area,1e-8)
  close(c.per_100000_km2,2e5/area)
}
close(first.per_100000_km2,8e5/(2*south+2*north))
for(const [field,value] of Object.entries({t90:.9219683302893067,t:.9153033302796274,s:.14556117033771443,
  rho:-.15773447826791198,sigma:-.15634584949695451,c:2.4947385209181903})){
  close(stats.compare(data,{...options,field}).delta,value)
}
// Exercise the real worker, including its JS-only fallback. Compare every
// published consumer's annual means and gaps, not just the headline change.
const src=packWorker(await inputs())
for(const jsOnly of [false,true]){
  const api=jsOnly?{instantiate(){throw Error('JS only')}}:WebAssembly
  const worker=new Function('self','WebAssembly',src+'\nreturn dispatch')({},api)
  const start=performance.now()
  const {data:current,check,audit}=await worker({action:'regional'})
  assert.equal(check.rows,909)
  assert.equal(check.wasm,!jsOnly)
  assert.deepEqual(Object.keys(audit.results),['npm','moon-js','moon-wasm-gc','moon-native'])
  assert.equal(audit.comparisons,42)
  for(const row of current.casts.flatMap(c=>c.levels).filter(Boolean))assert.ok(Number.isFinite(row.anomaly))
  for(const p of data.pressures)for(const k of stats.variables){
    const original=stats.annual(data,p,k)
    const values=stats.annual(current,p,k)
    for(const [i,y] of values.entries()){
      close(y.mean,original[i].mean)
      for(const {annual} of Object.values(audit.results))close(annual[p][k][i],y.mean)
    }
  }
  console.log('Regional levels, weights, coverage and 42 series verified',check.wasm?'JS + Wasm GC':'JS',
    (performance.now()-start).toFixed(1),'ms',check)
}
