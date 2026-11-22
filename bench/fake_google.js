// The fake Google alone under load (bench:C7): POST `/calendar/v3/freeBusy`
// with a week window, as every slot page asks it, as constant-arrival-rate
// steps (open model). Run before trusting a ladder step: a fake that cannot
// serve the top rate itself would cap every build there.
//
//   k6 run -e TARGET=http://localhost:3119 bench/fake_google.js
//
// FAKE_RATES   offered rates, requests/s, in order (1600,3200,6400,12800)
// FAKE_STEP_S  seconds per step (20)
// FAKE_NEW_CONN  1: a new TCP connection per request (k6
//              noConnectionReuse), as a client without keep-alive pays
// ROW_JSON     file for the row (bench/load.js `emit`)
import http from "k6/http";
import { Counter, Trend } from "k6/metrics";
import { BUDGET_MS, count, emit, numbers, peakWithinBudget, TREND_STATS, trend } from "./load.js";

const TARGET = (__ENV.TARGET || "http://localhost:3110").replace(/\/+$/, "");
const RATES = numbers(__ENV.FAKE_RATES, [1600, 3200, 6400, 12800]);
const STEP_S = numbers(__ENV.FAKE_STEP_S, [20])[0];
const NEW_CONN = __ENV.FAKE_NEW_CONN === "1";
const BODY = JSON.stringify({
  timeMin: "2026-11-23T00:00:00Z",
  timeMax: "2026-11-30T00:00:00Z",
  items: [{ id: "primary" }],
});
const PARAMS = {
  headers: { Authorization: "Bearer fake-access-token", "Content-Type": "application/json" },
  timeout: "10s",
};

const durations = {};
const errors = {};
const scenarios = {};
const thresholds = {};
RATES.forEach((rate, i) => {
  durations[rate] = new Trend(`fake_ms_${rate}`, true);
  errors[rate] = new Counter(`fake_errors_${rate}`);
  scenarios[`step_${rate}`] = {
    executor: "constant-arrival-rate",
    rate,
    timeUnit: "1s",
    duration: `${STEP_S}s`,
    preAllocatedVUs: Math.min(Math.ceil(rate / 10) + 5, 500),
    maxVUs: Math.min(Math.max(rate, 20), 2000),
    startTime: `${i * STEP_S}s`,
    gracefulStop: "5s",
    env: { STEP_RATE: String(rate) },
  };
  // A threshold on the tagged submetric makes k6 report it per step.
  thresholds[`dropped_iterations{scenario:step_${rate}}`] = ["count>=0"];
});

export const options = { scenarios, thresholds, noConnectionReuse: NEW_CONN, summaryTrendStats: TREND_STATS };

export default function () {
  const rate = Number(__ENV.STEP_RATE);
  const res = http.post(`${TARGET}/calendar/v3/freeBusy`, BODY, PARAMS);
  // With FAKE_NEW_CONN the TCP connect counts too: the client pays it.
  durations[rate].add(res.timings.blocked + res.timings.connecting + res.timings.duration);
  errors[rate].add(res.status === 200 ? 0 : 1);
}

export function handleSummary(data) {
  const steps = RATES.map((rate) => {
    const t = trend(data, `fake_ms_${rate}`);
    return {
      rate,
      count: t.count,
      achieved: t.count / STEP_S,
      dropped: count(data, `dropped_iterations{scenario:step_${rate}}`),
      p50: t.p50,
      p95: t.p95,
      p99: t.p99,
      error_rate: t.count ? count(data, `fake_errors_${rate}`) / t.count : 1,
    };
  });
  const top = steps[steps.length - 1];
  return emit({
    scenario: "fake_google",
    budget_ms: BUDGET_MS,
    new_conn: NEW_CONN,
    p50: top.p50,
    p95: top.p95,
    p99: top.p99,
    throughput: Math.max(...steps.map((s) => s.achieved)),
    peak: peakWithinBudget(steps),
    error_rate: top.error_rate,
    steps,
  });
}
