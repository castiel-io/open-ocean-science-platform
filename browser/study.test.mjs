import test from "node:test";
import assert from "node:assert/strict";
import { matchesStation, study } from "./study.mjs";
import { buildCache } from "./cache.mjs";

const path = "demo/12345/profiles/D12345_001.nc";
const index = new Blob([[
  "file,date,latitude,longitude,ocean,profiler_type,institution,date_update",
  path + ",20240229235959,0,179,P,123,XX,20240401120000"
].join("\n")]);

test("station identity includes time, direction, position and primary index", () => {
  const entry = {wmo:"12345", cycle:1, direction:"A", mode:"D", observed:"20240229235959",
    lat:0, lon:180};
  const p = {...entry, kind:"profile", profile:0, lat:0.0005, lon:-179.9996,
    juld:(Date.UTC(2024,1,29,23,59,59)-Date.UTC(1950,0,1))/86400000};
  assert.ok(matchesStation(entry, p));
  assert.ok(matchesStation(entry, {...p, juld:p.juld + 1/86400}));
  assert.equal(matchesStation({...entry, observed:"00990101000000"}, {...p,
    juld:(Date.UTC(1999,0,1)-Date.UTC(1950,0,1))/86400000}), false);
  for (const change of [{wmo:"012345"}, {cycle:2}, {direction:"D"}, {mode:"R"},
    {profile:1}, {juld:p.juld+2/86400}, {lat:0.0006}, {lat:null}, {lon:179.999}]) {
    assert.equal(matchesStation(entry, {...p, ...change}), false);
  }
  assert.equal(matchesStation({...entry, observed:null}, p), false);
});

test("reject ambiguous queries and missing selections before reading profile bytes", async () => {
  const sources = [{path}, {path:"demo/12345/profiles/D12345_002.nc"}];
  const opts = {sources, index, section:[10], bearing:0, atlas:{}};
  for (const change of [{options:{track:1}}, {options:{limit:2}}, {cacheFile:index},
    {section:[NaN]}, {sources:[sources[0],sources[0]]}, {levels:1}]) {
    await assert.rejects(study({...opts,...change}));
  }
  await assert.rejects(study(opts), /exactly one/);
  const cacheFile = await buildCache(index);
  await assert.rejects(study({...opts, index:undefined, cacheFile}), /exactly one/);
});
