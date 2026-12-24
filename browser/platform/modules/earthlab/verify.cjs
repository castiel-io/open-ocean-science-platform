'use strict';
const assert=require('node:assert/strict');
const fs=require('node:fs'), vm=require('node:vm'), path=require('node:path');
const source=fs.readFileSync(path.join(__dirname,'bundle.js'),'utf8');
assert(!/<\/script/i.test(source));
const context={};
vm.runInNewContext(source,context,{filename:'bundle.js'});
const labs=context.earthLabs;
assert.equal(labs.length,8);
const defaults=lab=>Object.fromEntries(lab.params.map(p=>[p.key,p.value]));
const run=(id,p={})=>{
  const lab=labs.find(l=>l.id===id);
  return lab.calc({...defaults(lab),...p});
};
let runs=0;
function check(lab,p){
  const r=lab.calc(p);
  assert(r.metrics.length>=3&&r.metrics.length<=5);
  for (const [name,value,unit] of r.metrics) {
    assert(name && typeof unit==='string' && Number.isFinite(+value));
  }
  for(const c of r.charts){
    assert(c.title && c.series.length);
    for(const s of c.series){
      let last=-Infinity;
      for(const [x,y] of s.points){
        assert(Number.isFinite(x)&&Number.isFinite(y)&&x>last,lab.id+' '+s.name);
        last=x;
      }
      assert(s.points.length>1);
    }
  }
  runs++;
}
for (const lab of labs){
  const p=defaults(lab);
  check(lab,p);
  for(const control of lab.params){
    const samples=control.options?control.options.map(([v])=>v):[control.min,control.max];
    for(const v of samples) check(lab,{...p,[control.key]:v});
  }
}
for(const region of [0,1]) for(let month=1;month<=12;month++) for(const quantity of [0,1]){
  check(labs.find(l=>l.id==='seaice'),{region,month,quantity});
}
for(const station of [1612340,8518750,8724580,9447130]) for(const days of [30,60]) for(const terms of [7,12]){
  check(labs.find(l=>l.id==='tides'),{station,days,terms});
}
for(const height of [0.05,0.30]) for(let period=4;period<=18;period++) for(const depth of [5,150]){
  const q=run('waves',{period,height,depth}).wave;
  const k=2*Math.PI/q.wavelength;
  assert(Math.abs((2*Math.PI/period)**2 - 9.80665*k*Math.tanh(k*depth)) < 1e-10);
  assert(Math.abs(q.flux-run('waves',{period,height,depth:50}).wave.flux)<1e-9);
}
assert.equal(run('waves').metrics.at(-1)[1],'98.05');
assert.equal(run('offshore').metrics[1][1],'18.56');
assert.equal(run('offshore',{wind:20}).metrics[0][1],'4900.0');
assert.equal(run('seaice').metrics[2][1],'2012');
assert.equal(run('seaice').metrics[3][1],'-11.56');
assert.equal(run('heat').metrics[0][1],'325.33');
assert.equal(run('heat',{layer:700}).metrics[2][1],'7.02');
assert.equal(run('sealevel').metrics[0][1],'101.15');
assert.equal(run('sealevel').metrics[2][1],'0.077');
assert.equal(run('sealevel',{base:2013}).metrics[0][1],'101.15');
assert.notEqual(run('sealevel',{base:2013}).metrics[3][1],run('sealevel').metrics[3][1]);
assert.equal([1612340,8518750,8724580,9447130].map(station=>+run('tides',{station}).metrics[0][1]).reduce((s,v)=>s+v),651);
const annual=Array.from({length:11},(_,i)=>run('climate',{year:2015+i}).metrics);
assert.equal(annual.reduce((s,r)=>s+Number(r[0][1]),0),97);
assert.equal(annual.reduce((s,r)=>s+Number(r[1][1]),0),1870);
assert.equal(run('climate',{year:2024}).charts[0].series[0].points.length,366);
assert.equal(run('climate',{year:2023,offset:0.1}).metrics[1][1],'335');
assert.equal(run('enso',{index:1}).charts[0].series[0].points.length,120);
console.log('OK',runs,'full result checks, plus dispersion, flux, and cross-checks on all 8 topics');
