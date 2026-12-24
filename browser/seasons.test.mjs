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

test("a four-week holdout cannot influence tide selection", async () => {
  const data = Array.from({length: 2280}, (_, hour) => ({
    t: new Date(Date.UTC(2020, 0, 1, hour)).toISOString().slice(0, 16).replace("T", " "),
    v: hour < 1608 ? "1" : "4", f: "0,0"
  }));
  const file = new Blob([JSON.stringify({metadata: {id:"demo"}, data})]);
  const query = {series:"tide-selection", files:[file], detail:true};
  const [summary, window] = await analyzeSeries(query);
  assert.equal(summary.selected7, 1);
  assert.equal(summary.scored_weeks, 4);
  assert.equal(window.weeks[0].test_offset_hours, 1608);
  assert.ok(summary.leads.every(x => Math.abs(x.errors.rmse_m - 3) < 1e-10));
  await assert.rejects(analyzeSeries({...query, files:[file,file]}));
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

test("both tails split by year, count missing years and leave flat scales ungraded", async () => {
  const csv = rows => new Blob(["date,sst_c\n", rows.join("\n")]);
  const base = [];
  for (let t=Date.UTC(1990,0,1); t<Date.UTC(2020,0,1); t+=86400000) {
    const stamp = new Date(t);
    base.push(stamp.toISOString().slice(0,10) + "," + (stamp.getUTCFullYear() % 2 ? 19 : 21));
  }
  const events = Array.from({length:17}, (_, i) =>
    new Date(Date.UTC(2020,11,29+i)).toISOString().slice(0,10) + "," +
    (i < 5 ? 16 : i === 10 || i === 11 ? 20 : 22));
  const input = csv([...events, "2023-01-01,"]);
  const opts = {series:"marine-extremes", detail:true, files:[csv(base),input]};
  const [report, heat, cold] = await analyzeSeries(opts);
  assert.equal(report.heat_events, 1);
  assert.equal(report.cold_events, 1);
  assert.equal(heat.max_category, 2);
  assert.equal(heat.duration_days, 12);
  assert.equal(cold.max_category, 4);
  assert.equal(cold.peak_anomaly_c, -4);
  assert.deepEqual(report.annual.map(y => y.cold.event_days), [3,2,0,0]);
  assert.deepEqual(report.annual.map(y => y.cold.starts), [1,0,0,0]);
  assert.deepEqual(report.annual.map(y => y.missing_days), [0,351,365,1]);
  assert.deepEqual(report.annual[1].heat.category_days, [0,10,0,0]);
  assert.equal(report.annual[1].heat.bridge_days, 2);
  const flat = csv(base.map(s => s.slice(0,11) + "20"));
  const [summary, warm, cool] = await analyzeSeries({...opts, files:[flat, input]});
  assert.equal(warm.max_category, null);
  assert.equal(cool.max_category, null);
  assert.equal(summary.annual[1].heat.ungraded_days, 10);
  assert.deepEqual(await analyzeSeries({...opts, detail:false}), [report]);
});

test("SST trends preserve the seasonal calendar and need complete years for event counts", async () => {
  function daily(first, last, value) {
    const lines = ["date,sst_c"];
    for (let t=Date.UTC(first,0,1); t<Date.UTC(last+1,0,1); t+=86400000) {
      const date = new Date(t).toISOString().slice(0,10);
      lines.push(date + "," + value(date));
    }
    return new Blob([lines.join("\n")]);
  }
  const base = daily(1990,2019, () => 20);
  const study = daily(2020,2023, d => {
    if (d.startsWith("2021-01") && Number(d.slice(8)) > 24) return "";
    return Number(d.slice(0,4))-2000;
  });
  const opts = {series:"sst-trend", files:[base,study], detail:true};
  const [summary,a,b,c] = await analyzeSeries(opts);
  assert.equal(summary.annual_c.years,3);
  assert.ok(Math.abs(summary.annual_c.per_decade - 10) < 1e-9);
  assert.equal(a.seasonal_c[0],null);
  assert.equal(b.anomaly_c,null);
  assert.equal(b.heat_days,null);
  assert.equal(b.monthly_days[0],24);
  assert.equal(b.monthly_c[1],1);
  assert.ok(Math.abs(c.seasonal_c[0] - 5/3) < 1e-10);
  assert.equal(c.heat_days,365);
  await assert.rejects(analyzeSeries({...opts, files:[base,base]}));
});

test("wave spectra reject reordered bands and incomplete timestamps, keeping gaps explicit", async () => {
  const hz = Array.from({length:47}, (_, i) =>
    (i === 0 ? .02 : i < 14 ? .0275 + .005*i : i < 40 ? .1 + .01*(i-14) : .365 + .02*(i-40)).toFixed(4));
  const header = "#YY MM DD hh mm " + hz.join(" ");
  const density = Array(47).fill("0.00");
  density[14] = "25.00";
  const good = "2024 01 01 00 10 " + density.join(" ");
  density[46] = "999.00";
  const gap = "2024 01 01 00 40 " + density.join(" ");
  const run = lines => analyzeSeries({series:"wave-spectrum", files:[new Blob([lines.join("\n")])], detail:true});
  const [stats, a, b] = await run([header,good,gap]);
  assert.equal(stats.complete,1);
  assert.equal(stats.incomplete,1);
  assert.equal(a.metrics.hm0_m,2);
  assert.equal(b.metrics,null);
  await assert.rejects(run([header.replace("0.1000","0.1100"),good]));
  await assert.rejects(run([header,gap,good]));
  await assert.rejects(run([header,good.slice(5)]));
});
