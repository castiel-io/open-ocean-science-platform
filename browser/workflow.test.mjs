import test from "node:test";
import assert from "node:assert/strict";
import { saveStudy, replayStudy, compareStudies } from "./workflow.mjs";

function fixture(cycle=1, reverse=false, depths=[10,50]) {
  const ids = ["12345","67890"];
  if (reverse) ids.reverse();
  const stations = [], rows = [];
  for (const [station,wmo] of ids.entries()) {
    const loc = {wmo,cycle,lat:5,lon:15,mode:"D",direction:"A"};
    const day = "2024010" + cycle + "000000";
    const entry = {...loc, file:"demo/" + wmo + "/profiles/D" + wmo + "_00" + cycle + ".nc",
      observed:day, updated:day};
    stations.push({station,entry,sha256:"a".repeat(64)});
    const levels = depths.map(depth_m => {
      const gap = cycle === 2 && depth_m === 50;
      return {depth_m,method:gap ? "gap" : "sample",source_levels:gap ? [] : [0],
        sa_g_kg:gap ? null : 35,ct_c:gap ? null : cycle + (wmo === "12345" ? 9 : 4),
        rho_kg_m3:gap ? null : 1025, sigma0_kg_m3:gap ? null : 25, speed_m_s:gap ? null : 1500};
    });
    rows.push({wmo,cycle,lat:5,lon:15,direction:"A",kind:"section_station",station,profile:0,levels,
      juld:(Date.UTC(2024,0,cycle)-Date.UTC(1950,0,1))/86400000});
  }
  return [{kind:"study",stations,depths_m:depths,grid_sha256:"b".repeat(64),
    boundaries_sha256:"c".repeat(64),matched:2,query:{},top_m:10,bottom_m:100,
    angle_deg:2,bearing_deg:15,levels:true}, {kind:"level",payload:"unused"}, ...rows];
}

test("save manifest and section only, reject incomplete and unsupported snapshots", async () => {
  const rows = fixture();
  const snapshot = saveStudy(rows);
  assert.ok(!snapshot.includes("unused"));
  assert.equal(JSON.parse(snapshot).sections.length,2);
  assert.throws(() => saveStudy(rows.slice(0,-1)));
  await assert.rejects(replayStudy({snapshot,files:[]}));
  await assert.rejects(replayStudy({snapshot:'{"format":"unknown"}',files:[1,2]}));
  await assert.rejects(replayStudy({snapshot:" ".repeat(2097153)}));
  rows[2].levels[0].ct_c = Infinity;
  assert.throws(() => saveStudy(rows));
});

test("cycle changes follow float identity, preserve gaps and use common depths only", () => {
  const first = fixture(), second = fixture(2,true,[5,10,50]);
  const r = compareStudies(first,second);
  assert.deepEqual(r.depths_m,[10,50]);
  assert.equal(r.stations[0].elapsed_hours,24);
  assert.equal(r.stations[0].after.station,1);
  assert.equal(r.stations[0].levels[0].delta.ct_c,1);
  assert.equal(r.stations[0].levels[1].delta,null);
  assert.equal(r.stations[0].levels[1].after_method,"gap");
  assert.equal(compareStudies(second,first).stations[0].levels[0].delta.ct_c,-1);
  assert.throws(() => compareStudies(first,fixture(2,false,[8])));
  second[0].stations[0].entry.wmo = second[2].wmo = "12345";
  assert.throws(() => compareStudies(first,second),/one cycle/);
});
