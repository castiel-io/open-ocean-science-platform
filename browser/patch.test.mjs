import test from "node:test";
import assert from "node:assert/strict";
import { surface } from "./surface.mjs";

const origin_m = [6371001.001, 10.25, -1.23];
const tile = (level, x, y) => ({level, x, y});
const root = Array.from({length:8}, (_,i) => tile(0,i%4,i>>2));
const grid = t => ({...t, heights_m:Array(9).fill(-200-t.level),
  values:[Array(9).fill(13+t.level),Array(9).fill(11)]});
const recipe = {op:"patch", n:3, origin_m, depths_m:[10,10.001]};
const coords = (layer, i) => layer.high_m[i].map((x,k) => (x + layer.low_m[i][k]) + origin_m[k]);

test("closed mixed-resolution shells have paired oriented edges and resolve a millimetre", () => {
  for (const mask of [1,2,3,5,7,10,15,18,31,42,53,85,90,101,127,128,151,171,211,254]) {
    const grids = root.flatMap((t,i) => mask & (1<<i) ?
      Array.from({length:4}, (_,k) => grid(tile(1,2*t.x+k%2,2*t.y+(k>>1)))) : grid(t));
    const patch = surface({...recipe,grids});
    assert.ok(patch.splits>0);
    assert.deepEqual(surface({...recipe,grids:grids.reverse()}),patch);
    const {terrain,layers} = patch;
    const edges = new Set();
    for (const [a,b,c] of terrain.triangles) {
      for (const [i,j] of [[a,b],[b,c],[c,a]]) {
        assert.notEqual(i,j);
        assert.ok(!edges.has(i+"/"+j));
        edges.add(i+"/"+j);
      }
    }
    for (const edge of edges) {
      const [i,j] = edge.split("/");
      assert.ok(edges.has(j+"/"+i));
    }
    assert.equal(terrain.values.length - edges.size/2 + terrain.triangles.length, 2);
    for (const layer of [terrain,...layers]) {
      assert.deepEqual(layer.triangles,terrain.triangles);
      for (let i=0;i<layer.values.length;++i) {
        for (const x of [...layer.high_m[i], ...layer.low_m[i]]) assert.equal(x,Math.fround(x));
        const radius = 6371000 + (layer.depth_m===null ? layer.values[i] : -layer.depth_m);
        assert.ok(Math.abs(Math.hypot(...coords(layer,i))-radius) < 3e-8);
      }
    }
  }
});

test("scheduled parents cover finer targets without merging missing stations", () => {
  const view = {op:"view",origin_m:[12000000,0,0],direction:[-1,0,0],up:[0,0,1],
    width:1280,height:720,fov_y_deg:55,max_tiles:128,tile_px:180};
  const request = {op:"schedule",view,capacity:256,max_loads:8,max_pending:8,resident:[],pending:[]};
  const start = surface(request);
  const cold = surface({...recipe,coverage:start.coverage,grids:[]});
  assert.equal(cold.missing.length,start.coverage.length);
  const {coverage} = surface({...request,resident:start.load});
  const patch = surface({...recipe,coverage,grids:start.load.map(grid)});
  assert.equal(patch.tiles.length,coverage.length);
  assert.ok(patch.splits>0 && patch.tiles.some(t=>t.tile.level>t.source.level));
  assert.throws(()=>surface({...recipe,coverage,grids:[]}));
});

test("missing nodes stay null and depth masks cannot connect through land", () => {
  const data = grid(tile(1,2,1));
  data.heights_m = [null,10,-10,-30,-30,-30,-30,-30,-30];
  data.values[0][4] = null;
  const patch = surface({...recipe,grids:[data]});
  const [a,b] = patch.layers;
  assert.deepEqual(a.values.slice(0,5),[null,null,14,14,null]);
  assert.deepEqual(b.values.slice(0,3),[null,null,null]);
  for (const layer of [patch.terrain,a,b]) {
    for (const i of layer.triangles.flat()) assert.notEqual(layer.high_m[i],null);
  }
  for (const bad of [{n:2},{origin_m:[1e10,0,0]},{depths_m:[1]},{depths_m:[2,1]},
    {coverage:[{tile:root[0],source:root[1]}]}, {grids:[data,data]}]) {
    assert.throws(()=>surface({...recipe,grids:[data],...bad}));
  }
});
