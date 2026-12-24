import test from "node:test";
import assert from "node:assert/strict";
import { analyzeSeries } from "./environment.mjs";

test("paired tide errors use UTC months, preserve holes and exclude holdout levels from both fits", async () => {
  const data = Array.from({length: 936}, (_, i) => {
    const day = new Date(Date.UTC(2024, 0, 25, i));
    return {t: day.toISOString().slice(0, 16).replace("T", " "),
      v: i < 768 ? "1" : "4", f: i === 769 ? "1,0" : "0,0"};
  });
  const station = new Blob([JSON.stringify({metadata: {id: "demo"}, data})]);
  const query = {series: "constituents", files: [station], detail: true};
  const [report, week] = await analyzeSeries(query);
  assert.equal(report.weeks, 1);
  assert.equal(week.holdout, 167);
  assert.equal(report.months[1].paired.hours, 95);
  assert.equal(report.months[2].paired.hours, 72);
  assert.equal(report.months[0].paired.rmse12_m, null);
  assert.equal(report.full_fit.length, 12);
  assert.deepEqual(report.paired, week.paired);
  for (const e of [week.paired.rmse7_m, week.paired.rmse12_m]) assert.ok(Math.abs(e - 3) < 1e-10);
  await assert.rejects(analyzeSeries({...query, files: [station, station]}));
});
