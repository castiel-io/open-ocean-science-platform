import { readFileSync, existsSync } from "node:fs";
import assert from "node:assert/strict";
import vm from "node:vm";
const env={};
const source=readFileSync(new URL("bundle.js",import.meta.url),"utf8");
vm.runInNewContext(source,env);
assert.deepEqual(Object.keys(env).sort(),["budgetChange","loadOceanLine","oceanLabs"]);
const labs=env.oceanLabs;
const get=id=>labs.find(m=>m.id===id).calc;
const close=(a,b,tol=1e-8)=>assert.ok(Math.abs(a-b)<tol,a+" vs "+b);
assert.equal(new Set(labs.map(m=>m.id)).size,12);
const presets = new URL("../profiles/bundle.js",import.meta.url);
if(existsSync(presets)) vm.runInNewContext(readFileSync(presets,"utf8"),env);
const profiles=env.ProfileEngine?.profiles||[];
const combinations = params => params.reduce((list,p)=>{
  const values=p.options?p.options.map(v=>v[0]):[...new Set([p.min,p.value,p.max])];
  return list.flatMap(input=>values.map(v=>({...input,[p.key]:v})));
},[{}]);
let count=0;
for(const lab of labs) {
  const split=["hydro","modes","mixing","oxygen","optics"].includes(lab.id);
  const active=lab.visibleParams?.({kind:"model"})??lab.params;
  const modelParams=active.filter(d=>!["kind","top","bottom","count","wavelength"].includes(d.key));
  const cases=split?combinations(modelParams).map(p=>({...p,kind:"model"})):combinations(active);
  let checks=0;
  for(const p of cases) {
    for(const profile of lab.id==="hydro"?[...profiles,undefined]:[undefined]) {
      const id=lab.id+" "+JSON.stringify(p);
      const out=lab.calc(p,profile);
      const {metrics,charts}=out;
      assert.ok(metrics.length>=3 && metrics.length<=5 && charts.length>=1 && charts.length<=3,id);
      for(const m of metrics) {
        assert.equal(m.length,3,id);
        assert.ok(m.every(v=>typeof v==="string"&&!/NaN|Infinity|undefined/.test(v)),id);
      }
      for(const graph of charts) {
        assert.ok(graph.title && graph.series.length>0 && graph.xUnit && graph.yUnit,id);
        for(const line of graph.series) {
          assert.ok(line.name && line.points.length>=2,id);
          for(const row of line.points) assert.ok(row.length===2 && row.every(Number.isFinite),id);
        }
      }
      const pts=charts[0].series[0].points;
      if(lab.id==="hydro"){
        if(profile) assert.equal(charts[1].series[0].name,"当前剖面",id);
        assert.equal(pts.find(([v])=>v===p.reference)[1],0,id);
      }
      if(lab.id==="mixing") for(let i=0;i<pts.length;i++){
        close(charts[0].series.reduce((n,s)=>n+s.points[i][1],0),100);
      }
      if(lab.id==="modes") for(const wave of charts[0].series){
        const w=wave.points;
        close(w[0][1],0); close(w.at(-1)[1],0); close(Math.max(...w.map(v=>Math.abs(v[1]))),1);
      }
      if(lab.id==="drift" && p.kind==="oil") for(let i=0;i<pts.length;i++){
        close(charts[1].series.reduce((n,s)=>n+s.points[i][1],0),1000);
      }
      if(lab.id==="drift" && p.kind==="particle") assert.equal(metrics[3][1],"24",id);
      if(lab.id==="drift" && p.kind==="plastic") {
        const bottom=charts[1].series[0].points.at(-1);
        assert.ok(bottom[1]<=30 && bottom[0]<=p.hours+1e-9,id);
        if(p.hours===48) { close(bottom[1],30); assert.ok(bottom[0]<p.hours,id); }
      }
      if(lab.id==="tsunami") for(let i=1;i<pts.length;i++) assert.ok(pts[i][1]>pts[i-1][1],id);
      if(lab.id==="surge") for(let i=0;i<pts.length;i++)
        close(pts[i][1],charts[0].series[1].points[i][1]+charts[0].series[2].points[i][1]);
      if(lab.id==="estuary") close(metrics[1][1]-metrics[0][1],p.river,.11);
      if(lab.id==="carbonate"){
        assert.ok(Number(metrics[1][1])<=0,id);
        for(let i=1;i<pts.length;i++) assert.ok(pts[i][1]<pts[i-1][1],id);
      }
      if(lab.id==="oxygen") assert.equal(metrics[0][1],p.oxygen<p.threshold?"低于阈值":"未低于阈值",id);
      if(lab.id==="optics"){
        close(pts[0][1],100);
        for(let i=1;i<pts.length;i++) assert.ok(pts[i][1]<pts[i-1][1],id);
      }
      if(lab.id==="chlorophyll") assert.equal(pts.length,12,id);
      checks++;
    }
  }
  count+=checks; console.log(lab.id,checks,"passed");
}
const flow=get("hydro")({kind:"model",delta:0},profiles[0]);
for(const [,v] of flow.charts[0].series[0].points) close(v,0);
const shape=get("modes")({kind:"model",depth:3000,upper:3,lower:3});
close(Number(shape.metrics[0][1]),9/Math.PI,.00051);
const fixed=get("currents")({east:0,north:0,shear:0});
close(Number(fixed.metrics[0][1]),0);
assert.equal(get("oxygen")({oxygen:2,threshold:2}).metrics[0][1],"未低于阈值");
assert.equal(get("chlorophyll")({peak:0}).metrics[3][1],"0");
assert.equal(get("carbonate")({add:0}).metrics[1][1],"0.000");
const dark=get("optics")({kd:.025,depth:50});
close(Number(dark.metrics[0][1]),100*Math.exp(-1.25),.00051);
assert.equal(get("surge")({wind:0,pressure:1013.25}).metrics[0][1],"0.000");
const particle=get("drift");
for(const members of [4,24,96]) for(const startSd of [0,500]) for(const biasSd of [0,.15]) {
  const params={kind:"particle",members,startSd,biasSd,diffusion:0,hours:48,east:.8,north:.8};
  const r=particle(params), e=r.ensemble;
  assert.equal(e,r.download.ensemble);
  assert.equal(e.complete,members);
  assert.equal(e.endpoints.length,members);
  assert.ok(e.endpoints.every(point=>point.length===2&&point.every(Number.isFinite)));
  assert.ok(e.center.every(Number.isFinite));
  assert.ok(e.r90>=e.r50 && e.r50>=0 && e.rms>=0);
  if(!startSd&&!biasSd) {
    close(e.r90,0,1e-6); close(e.rms,0,1e-6);
    for(const point of e.endpoints) {
      close(point[0],e.center[0],1e-6); close(point[1],e.center[1],1e-6);
    }
  }
}
assert.deepEqual(particle({members:36}),particle({members:36}));
assert.equal(particle({kind:"oil"}).ensemble,undefined);
assert.equal(count,1053+54*profiles.length);
console.log("PASS",count,"combinations,",profiles.length,"profile presets and synthetic fallback");
