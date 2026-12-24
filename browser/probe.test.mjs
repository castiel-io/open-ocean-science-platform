import test from "node:test";
import assert from "node:assert/strict";
import {surface} from "./surface.mjs";

const R = 6371000;
const grid = (x, level = 14, y = 1 << level) => ({
  x, y, level, heights_m: Array(9).fill(-300),
  values: [Array.from({length: 9}, (_,i) => 10 + Math.floor(i/3))]
});
const recipe = {n:3, depths_m:[100]};
const point = (field, i) => field.high_m[i].map((h,k) => h + field.low_m[i][k]);
const near = (x,y,tol=1e-7) => assert.ok(Math.abs(x-y) <= tol, x+" vs "+y);

test("a ray returns scalar and metre coordinates on the exact planar triangles", () => {
  const q = {...recipe, grids:[grid(32768)]};
  const {layers:[water]} = surface({...q,op:"patch",origin_m:[0,0,0]});
  const corners = water.triangles[0].map(i => point(water,i));
  const weights = [0.25,0.25,0.5];
  const target = [0,1,2].map(k => corners.reduce((s,p,i)=>s+weights[i]*p[k],0));
  const origin_m = target.map((x,i)=>x+[500,-30,4][i]);
  const probe = {...q,op:"probe",origin_m,direction:[-500,30,-4]};
  const {terrain,layers:[{hit}]} = surface(probe);
  assert.deepEqual(hit.indices,water.triangles[0]);
  near(hit.value,10.5,1e-10);
  near(hit.distance_m,Math.hypot(500,30,4));
  near(hit.elevation_m,Math.hypot(...target)-R);
  assert.ok(hit.elevation_m < -100 && terrain.distance_m > hit.distance_m);
  hit.weights.forEach((w,i)=>near(w,weights[i],1e-10));
  hit.point_m.forEach((v,i)=>near(v,target[i]));
  q.grids[0].values[0][4] = null;
  assert.equal(surface(probe).layers[0].hit,null);
  q.grids[0].heights_m[4] = null;
  assert.equal(surface(probe).terrain,null);
});

test("a foreground ridge blocks a deeper hit even when the ray continues over water", () => {
  const a = grid(32767), b = grid(32768);
  for (let i=0;i<9;i+=3) a.heights_m[i+2] = b.heights_m[i] = 500;
  const q = {...recipe,op:"probe",origin_m:[R+600,-200,50],direction:[-1,1,0]};
  const clear = surface({...q,grids:[b]});
  assert.ok(clear.layers[0].hit);
  const blocked = surface({...q,grids:[a,b]});
  assert.ok(blocked.terrain.distance_m < clear.layers[0].hit.distance_m);
  assert.equal(blocked.layers[0].hit,null);
});

test("clipping follows date-line seams, fine edges and holes with no duplicate segments", () => {
  const grids = [grid(32767,13),grid(0),grid(0,14,16385)];
  grids[2].values[0] = grids[2].values[0].map(v=>v+2);
  const q = {...recipe,op:"slice",grids,normal:[0,4,0],offset_m:0};
  const cut = surface(q);
  assert.deepEqual(cut,surface({...q,grids:grids.slice().reverse()}));
  for (const {points,segments} of [cut.terrain,...cut.layers]) {
    assert.equal(segments.length,4);
    assert.equal(points.length,5);
    assert.ok(points.every(p=>Math.abs(p.lon)===180));
    assert.deepEqual(points.map(p=>segments.flat().filter(i=>p===points[i]).length).sort(),[1,1,2,2,2]);
  }
  const across = surface({...q, normal:[0,0,1],offset_m:103});
  const {points,segments} = across.layers[0];
  assert.equal(points.length,segments.length+1);
  assert.equal(points.filter(p=>Math.abs(p.lon)===180).length,1);
  assert.ok(points.some(p=>p.lon>0) && points.some(p=>p.lon<0));
  for (const p of points) near(p.point_m[2],103);
  const hit = surface({...recipe,op:"probe",grids,origin_m:[-R-300,0,103],direction:[1,0,0]}).layers[0].hit;
  const seam = points.find(p=>Math.abs(p.lon)===180);
  near(hit.value,seam.value);
  near(hit.point_m[0],seam.point_m[0]);
  grids[1].values[0][3]=null;
  const gap = surface(q);
  assert.equal(gap.layers[0].segments.length,2);
  assert.equal(gap.terrain.segments.length,4);
});

test("scheduled holes remain explicit and cannot produce intersections", () => {
  const coverage = [{tile:{level:14,x:32768,y:16384},source:null}];
  const q = {...recipe,coverage,grids:[]};
  const result = surface({...q,op:"slice",normal:[0,1,0],offset_m:0});
  assert.deepEqual(result.missing,coverage.map(x=>x.tile));
  assert.deepEqual(result.terrain.segments,[]);
  const probe = surface({...q,op:"probe",origin_m:[R+1,0,0],direction:[-1,0,0]});
  assert.deepEqual(probe.missing,result.missing);
  assert.equal(probe.terrain,null);
  assert.equal(probe.layers[0].hit,null);
});

test("a distant ray includes a depth layer exactly on the seabed", () => {
  const x = (R - 100 + 1220000000) / Math.SQRT2;
  const request = {...recipe, op:"probe", origin_m:[x,x,0], direction:[-1,-1,0],
    grids:[{level:6, x:160, y:64, heights_m:Array(9).fill(-100), values:[Array(9).fill(7)]}]};
  const {terrain,layers:[{hit}]} = surface(request);
  assert.ok(terrain && hit);
  near(hit.value,7);
  near(hit.distance_m,terrain.distance_m);
});
