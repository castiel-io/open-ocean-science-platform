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

test("constant references, leap dates, cool bridges and missing SST samples stay distinct", async () => {
  const csv = rows => new Blob(["date,sst_c\n", rows.join("\n")]);
  const baseline = [];
  for (let t = Date.UTC(1990, 0, 1); t < Date.UTC(2020, 0, 1); t += 86400000) {
    baseline.push(new Date(t).toISOString().slice(0, 10) + ",20.1");
  }
  const base = csv(baseline);
  const study = csv(Array.from({length: 19}, (_, i) => {
    const day = new Date(Date.UTC(2020, 1, 24 + i)).toISOString().slice(0, 10);
    return day + "," + (i === 12 ? "" : i === 5 || i === 6 ? "20.1" : "22.1");
  }));
  const query = {series: "marine-heatwaves", files: [base, study], detail: true};
  const [report, first, last] = await analyzeSeries(query);
  assert.equal(report.event_count, 2);
  assert.equal(report.missing_days, 1);
  assert.equal(report.event_days, 18);
  assert.equal(report.above_days, 16);
  assert.equal(first.duration_days, 12);
  assert.equal(first.above_days, 10);
  assert.ok(Math.abs(first.cumulative_c_days - 20) < 1e-9);
  assert.equal(last.duration_days, 6);
  await assert.rejects(analyzeSeries({...query, files: [base, base]}));
  await assert.rejects(analyzeSeries({...query, files: [csv(baseline.slice(1)), study]}));
  const [missing] = await analyzeSeries({...query, files: [base, csv(["2020-01-01,", "2020-01-03,"])]});
  assert.equal(missing.mean_anomaly_c, null);
  assert.equal(missing.missing_days, 3);
});
